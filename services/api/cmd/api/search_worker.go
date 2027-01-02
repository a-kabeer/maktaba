package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

var ErrSearchQueueFull = errors.New("search queue full")

type persistentEnvelope struct {
	Ok     bool            `json:"ok"`
	Result json.RawMessage `json:"result"`
	Error  string          `json:"error"`
}

type searchWorker struct {
	binary         string
	indexDir       string
	dictionaryMode bool
	cmd            *exec.Cmd
	stdin          io.WriteCloser
	stdout         *bufio.Reader
	mu             sync.Mutex
	closed         bool
}

func newSearchWorker(binary, indexDir string, dictionaryMode bool) *searchWorker {
	return &searchWorker{binary: binary, indexDir: indexDir, dictionaryMode: dictionaryMode}
}

func (w *searchWorker) ensureStartedLocked() error {
	if w.closed {
		return errors.New("search worker pool is closed")
	}
	if w.cmd != nil && w.cmd.Process != nil && w.cmd.ProcessState == nil {
		return nil
	}
	args := []string{"--index-dir", w.indexDir}
	if w.dictionaryMode {
		args = append(args, "--dictionary")
	}
	args = append(args, "--serve")
	cmd := exec.Command(w.binary, args...)
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		_ = stdin.Close()
		return err
	}
	cmd.Stderr = io.Discard
	if err := cmd.Start(); err != nil {
		_ = stdin.Close()
		_ = stdout.Close()
		return err
	}
	w.cmd = cmd
	w.stdin = stdin
	w.stdout = bufio.NewReaderSize(stdout, 256*1024)
	return nil
}

func (w *searchWorker) killLocked() {
	if w.stdin != nil {
		_ = w.stdin.Close()
		w.stdin = nil
	}
	if w.cmd != nil && w.cmd.Process != nil {
		_ = w.cmd.Process.Kill()
		_, _ = w.cmd.Process.Wait()
	}
	w.cmd = nil
	w.stdout = nil
}

func (w *searchWorker) queryRaw(ctx context.Context, payload []byte) (json.RawMessage, error) {
	w.mu.Lock()
	defer w.mu.Unlock()

	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if err := w.ensureStartedLocked(); err != nil {
		return nil, err
	}

	line := make([]byte, len(payload)+1)
	copy(line, payload)
	line[len(payload)] = '\n'

	if _, err := w.stdin.Write(line); err != nil {
		w.killLocked()
		return nil, fmt.Errorf("search worker write failed: %w", err)
	}

	type readResult struct {
		data []byte
		err  error
	}
	ch := make(chan readResult, 1)
	go func(r *bufio.Reader) {
		b, e := r.ReadBytes('\n')
		ch <- readResult{data: b, err: e}
	}(w.stdout)

	select {
	case <-ctx.Done():
		w.killLocked()
		return nil, ctx.Err()
	case res := <-ch:
		if res.err != nil {
			w.killLocked()
			return nil, fmt.Errorf("search worker read failed: %w", res.err)
		}
		var env persistentEnvelope
		if err := json.Unmarshal(res.data, &env); err != nil {
			return nil, fmt.Errorf("search worker invalid JSON: %w", err)
		}
		if !env.Ok {
			return nil, errors.New(env.Error)
		}
		return env.Result, nil
	}
}

func (w *searchWorker) close() {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.closed = true
	w.killLocked()
}

// SearchWorkerPool manages a bounded pool of persistent `maktaba-search --serve`
// processes with bounded queue backpressure, crash auto-restart, and timeouts.
type SearchWorkerPool struct {
	workers      chan *searchWorker
	all          []*searchWorker
	queueSlots   chan struct{}
	queueTimeout time.Duration
}

func NewSearchWorkerPool(binary, indexDir string, size int, dictionaryMode bool) *SearchWorkerPool {
	if size < 1 {
		size = 1
	}
	if size > 16 {
		size = 16
	}
	maxQueue := size * 32
	if maxQueue < 16 {
		maxQueue = 16
	}
	ch := make(chan *searchWorker, size)
	all := make([]*searchWorker, 0, size)
	for i := 0; i < size; i++ {
		w := newSearchWorker(binary, indexDir, dictionaryMode)
		all = append(all, w)
		ch <- w
	}
	return &SearchWorkerPool{
		workers:      ch,
		all:          all,
		queueSlots:   make(chan struct{}, maxQueue),
		queueTimeout: 5 * time.Second,
	}
}

func (p *SearchWorkerPool) QueryRaw(ctx context.Context, payload []byte) (json.RawMessage, error) {
	// Bounded queue admission check (fail fast with backpressure instead of unbounded goroutines).
	select {
	case p.queueSlots <- struct{}{}:
		defer func() { <-p.queueSlots }()
	default:
		return nil, ErrSearchQueueFull
	}

	waitTimer := time.NewTimer(p.queueTimeout)
	defer waitTimer.Stop()

	select {
	case <-ctx.Done():
		return nil, ctx.Err()
	case <-waitTimer.C:
		return nil, ErrSearchQueueFull
	case w := <-p.workers:
		defer func() { p.workers <- w }()
		return w.queryRaw(ctx, payload)
	}
}

func (p *SearchWorkerPool) Search(ctx context.Context, payload []byte) (tantivySearchOutput, error) {
	raw, err := p.QueryRaw(ctx, payload)
	if err != nil {
		return tantivySearchOutput{}, err
	}
	var out tantivySearchOutput
	if err := json.Unmarshal(raw, &out); err != nil {
		return tantivySearchOutput{}, err
	}
	return out, nil
}

func (p *SearchWorkerPool) Close() {
	for _, w := range p.all {
		w.close()
	}
}

type managedPool struct {
	pool      *SearchWorkerPool
	metaSize  int64
	metaMtime time.Time
}

var (
	globalSearchPoolMu sync.Mutex
	globalSearchPools  = map[string]*managedPool{}
)

func configuredSearchPoolSize() int {
	if raw := strings.TrimSpace(os.Getenv("TANTIVY_SEARCH_WORKERS")); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n >= 1 && n <= 16 {
			return n
		}
	}
	return 2
}

func getSearchWorkerPool(binary, indexDir string) *SearchWorkerPool {
	return getWorkerPool(binary, indexDir, false)
}

func getDictionaryWorkerPool(binary, indexDir string) *SearchWorkerPool {
	return getWorkerPool(binary, indexDir, true)
}

func getWorkerPool(binary, indexDir string, dictionaryMode bool) *SearchWorkerPool {
	mode := "passages"
	if dictionaryMode {
		mode = "dict"
	}
	metaSize, metaMtime := statSig(filepath.Join(indexDir, "meta.json"))
	key := binary + "\x00" + mode + "\x00" + indexDir
	globalSearchPoolMu.Lock()
	defer globalSearchPoolMu.Unlock()
	if mp, ok := globalSearchPools[key]; ok {
		if mp.metaSize == metaSize && mp.metaMtime.Equal(metaMtime) {
			return mp.pool
		}
		// Index updated on disk: close stale workers and reload cleanly.
		go mp.pool.Close()
	}
	pool := NewSearchWorkerPool(binary, indexDir, configuredSearchPoolSize(), dictionaryMode)
	globalSearchPools[key] = &managedPool{
		pool:      pool,
		metaSize:  metaSize,
		metaMtime: metaMtime,
	}
	return pool
}
