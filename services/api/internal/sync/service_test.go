package sync

import (
	"errors"
	"fmt"
	stdsync "sync"
	"testing"
	"time"
)

func TestConcurrentPushProducesGaplessRevisionsAndIdempotentReplay(t *testing.T) {
	eng := NewEngine(func() time.Time { return time.Unix(1000, 0) })

	const workers = 10
	var wg stdsync.WaitGroup
	wg.Add(workers)
	for i := 0; i < workers; i++ {
		go func(idx int) {
			defer wg.Done()
			_, err := eng.Push("user-1", fmt.Sprintf("dev-%d", idx), []IncomingChange{
				{
					ChangeID:    fmt.Sprintf("chg-%d", idx),
					EntityType:  "bookmarks",
					EntityID:    fmt.Sprintf("bm-%d", idx),
					Operation:   OpUpsert,
					PayloadJSON: `{"label":"page"}`,
				},
			})
			if err != nil {
				t.Errorf("unexpected push error: %v", err)
			}
		}(i)
	}
	wg.Wait()

	changes, currentRev, err := eng.Pull("user-1", "dev-0", 0, 50)
	if err != nil {
		t.Fatalf("pull failed: %v", err)
	}
	if currentRev != workers || len(changes) != workers {
		t.Fatalf("expected %d gapless revisions, got rev=%d len=%d", workers, currentRev, len(changes))
	}
	for i, ch := range changes {
		want := int64(i + 1)
		if ch.Revision != want {
			t.Fatalf("gap detected at index %d: got rev %d want %d", i, ch.Revision, want)
		}
	}

	// Idempotent replay of existing change_id must NOT advance revision.
	replayRes, err := eng.Push("user-1", "dev-0", []IncomingChange{
		{
			ChangeID:    "chg-0",
			EntityType:  "bookmarks",
			EntityID:    "bm-0",
			Operation:   OpUpsert,
			PayloadJSON: `{"label":"page"}`,
		},
	})
	if err != nil {
		t.Fatalf("replay failed: %v", err)
	}
	if len(replayRes.Accepted) != 1 || !replayRes.Accepted[0].Replayed {
		t.Fatalf("expected Replayed=true, got %+v", replayRes.Accepted)
	}
	if replayRes.CurrentRevision != workers {
		t.Fatalf("replay advanced revision: got %d want %d", replayRes.CurrentRevision, workers)
	}
}

func TestNotesRevisionMismatchProducesNonDestructiveConflict(t *testing.T) {
	eng := NewEngine(func() time.Time { return time.Unix(2000, 0) })

	r1, err := eng.Push("u1", "d1", []IncomingChange{
		{ChangeID: "c1", EntityType: "notes", EntityID: "n1", Operation: OpUpsert, BaseRevision: 0, PayloadJSON: `{"body":"v1"}`},
	})
	if err != nil || len(r1.Conflicts) != 0 {
		t.Fatalf("initial push failed: %v conflicts=%v", err, r1.Conflicts)
	}

	r2, err := eng.Push("u1", "d2", []IncomingChange{
		{ChangeID: "c2", EntityType: "notes", EntityID: "n1", Operation: OpUpsert, BaseRevision: 0, PayloadJSON: `{"body":"v2-stale"}`},
	})
	if err != nil {
		t.Fatalf("push returned unexpected error: %v", err)
	}
	if len(r2.Conflicts) != 1 || r2.Conflicts[0].ConflictType != "REVISION_MISMATCH" {
		t.Fatalf("expected REVISION_MISMATCH conflict, got %+v", r2.Conflicts)
	}
	if r2.Conflicts[0].ServerPayload != `{"body":"v1"}` {
		t.Fatalf("server text was overwritten!")
	}
}

func TestPrunedCursorReturns410ResyncRequiredAndRevokedDeviceRejected(t *testing.T) {
	eng := NewEngine(func() time.Time { return time.Unix(3000, 0) })
	_, _ = eng.Push("u1", "d1", []IncomingChange{
		{ChangeID: "c1", EntityType: "bookmarks", EntityID: "b1", Operation: OpUpsert, PayloadJSON: `{}`},
		{ChangeID: "c2", EntityType: "bookmarks", EntityID: "b1", Operation: OpDelete, PayloadJSON: `{}`},
	})

	eng.PruneBefore("u1", 2)
	_, _, err := eng.Pull("u1", "d1", 1, 50)
	if !errors.Is(err, ErrResyncRequired) {
		t.Fatalf("expected ErrResyncRequired (410), got %v", err)
	}

	eng.RevokeDevice("u1", "d1")
	_, _, err = eng.Pull("u1", "d1", 2, 50)
	if !errors.Is(err, ErrDeviceRevoked) {
		t.Fatalf("expected ErrDeviceRevoked (401), got %v", err)
	}
}
