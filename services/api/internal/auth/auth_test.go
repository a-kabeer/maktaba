package auth

import (
	"errors"
	"sync"
	"testing"
	"time"
)

func TestOTPAtomicConsumptionAndRateLimits(t *testing.T) {
	now := time.Unix(10000, 0).UTC()
	svc := NewOTPService([]byte("test-server-pepper-32-bytes-long"), func() time.Time { return now })

	if _, err := svc.Issue("ch-1", "scholar@example.org", "123456"); err != nil {
		t.Fatalf("issue failed: %v", err)
	}

	// Resend within 60s must be rejected.
	if _, err := svc.Issue("ch-2", "scholar@example.org", "654321"); !errors.Is(err, ErrResendCooldown) {
		t.Fatalf("expected ErrResendCooldown, got %v", err)
	}

	// 10-way concurrent verification race: exactly 1 succeeds, 9 fail.
	var wg sync.WaitGroup
	var mu sync.Mutex
	successes := 0
	wg.Add(10)
	for i := 0; i < 10; i++ {
		go func() {
			defer wg.Done()
			if err := svc.VerifyAndConsume("ch-1", "scholar@example.org", "123456"); err == nil {
				mu.Lock()
				successes++
				mu.Unlock()
			}
		}()
	}
	wg.Wait()
	if successes != 1 {
		t.Fatalf("expected exactly 1 OTP consumption success, got %d", successes)
	}

	// Advance past cooldown -> issuing new challenge works and invalidates old active ones.
	now = now.Add(61 * time.Second)
	if _, err := svc.Issue("ch-2", "scholar@example.org", "111222"); err != nil {
		t.Fatalf("second issue failed: %v", err)
	}
	// 5 wrong attempts lock the challenge.
	for i := 0; i < 5; i++ {
		err := svc.VerifyAndConsume("ch-2", "scholar@example.org", "000000")
		if i == 4 && !errors.Is(err, ErrOTPLocked) {
			t.Fatalf("expected ErrOTPLocked on 5th failure, got %v", err)
		}
	}
}

func TestRefreshTokenRotationAndFamilyReplayRevocation(t *testing.T) {
	now := time.Unix(20000, 0).UTC()
	store := NewRefreshTokenStore(func() time.Time { return now })

	t1, err := store.Issue("user-1", "dev-1", "fam-1", 24*time.Hour)
	if err != nil {
		t.Fatalf("issue failed: %v", err)
	}

	t2, uid, did, fid, err := store.Rotate(t1, 24*time.Hour)
	if err != nil || uid != "user-1" || did != "dev-1" || fid != "fam-1" || t2 == t1 {
		t.Fatalf("rotate failed: err=%v uid=%s did=%s fid=%s", err, uid, did, fid)
	}

	// Replaying rotated token t1 MUST revoke the entire family (including t2!).
	if _, _, _, _, err := store.Rotate(t1, 24*time.Hour); !errors.Is(err, ErrRefreshTokenReplayed) {
		t.Fatalf("expected ErrRefreshTokenReplayed on t1, got %v", err)
	}
	if _, _, _, _, err := store.Rotate(t2, 24*time.Hour); !errors.Is(err, ErrRefreshTokenReplayed) {
		t.Fatalf("expected family revocation to reject t2, got %v", err)
	}
}
