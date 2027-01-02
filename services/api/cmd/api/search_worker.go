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
	"strconv"
	"strings"
	"sync"
)

type persistentSearchResponse struct {
	Ok     bool                 `json:"ok"`
	Result tantivySearchOutput  `json:"result"`
	Error  string               `json:"error"`
}

type searchWorker struct {
	binary   string
	indexDir string
	cmd      *exec.Cmd
	stdin    io.WriteCloser
	stdout   *bufio.Reader
	mu       sync.Mutex
	closed   bool
}

func newSearchWorker(binary, indexDir string) *searchWorker {
	return &searchWorker{binary: binary, indexDir: indexDir}
}

func (w *searchWorker) ensureStartedLocked() error {
	if w.closed {
		return errors.New("search worker pool is closed")
	}
	if w.cmd != nil && w.cmd.Process != nil && w.cmd.ProcessState == nil {
		return nil
	}
	cmd := exec.Command(w.binary, "--index-dir", w.indexDir, "--serve")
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

func (w *searchWorker) query(ctx context.Context, payload []byte) (tantivySearchOutput, error) {
	w.mu.Lock()
	defer w.mu.Unlock()

	if err := ctx.Err(); err != nil {
		return tantivySearchOutput{}, err
	}
	if err := w.ensureStartedLocked(); err != nil {
		return tantivySearchOutput{}, err
	}

	line := make([]byte, len(payload)+1)
	copy(line, payload)
	line[len(payload)] = '\n'

	if _, err := w.stdin.Write(line); err != nil {
		w.killLocked()
		return tantivySearchOutput{}, fmt.Errorf("search worker write failed: %w", err)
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
		return tantivySearchOutput{}, ctx.Err()
	case res := <-ch:
		if res.err != nil {
			w.killLocked()
			return tantivySearchOutput{}, fmt.Errorf("search worker read failed: %w", res.err)
		}
		var env persistentSearchResponse
		if err := json.Unmarshal(res.data, &env); err != nil {
			return tantivySearchOutput{}, fmt.Errorf("search worker invalid JSON: %w", err)
		}
		if !env.Ok {
			return tantivySearchOutput{}, errors.New(env.Error)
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
// processes so the Go API never spawns a Rust subprocess per request.
type SearchWorkerPool struct {
	workers chan *searchWorker
	all     []*searchWorker
}

func NewSearchWorkerPool(binary, indexDir string, size int) *SearchWorkerPool {
	if size < 1 {
		size = 1
	}
	if size > 16 {
		size = 16
	}
	ch := make(chan *searchWorker, size)
	all := make([]*searchWorker, 0, size)
	for i := 0; i < size; i++ {
		w := newSearchWorker(binary, indexDir)
		all = append(all, w)
		ch <- w
	}
	return &SearchWorkerPool{workers: ch, all: all}
}

func (p *SearchWorkerPool) Search(ctx context.Context, payload []byte) (tantivySearchOutput, error) {
	select {
	case <-ctx.Done():
		return tantivySearchOutput{}, ctx.Err()
	case w := <-p.workers:
		defer func() { p.workers <- w }()
		return w.query(ctx, payload)
	}
}

func (p *SearchWorkerPool) Close() {
	for _, w := range p.all {
		w.close()
	}
}

var (
	globalSearchPoolMu sync.Mutex
	globalSearchPools  = map[string]*SearchWorkerPool{}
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
	key := binary + "\x00" + indexDir
	globalSearchPoolMu.Lock()
	defer globalSearchPoolMu.Unlock()
	if pool, ok := globalSearchPools[key]; ok {
		return pool
	}
	pool := NewSearchWorkerPool(binary, indexDir, configuredSearchPoolSize())
	globalSearchPools[key] = pool
	return pool
}
