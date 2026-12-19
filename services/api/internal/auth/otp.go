package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"errors"
	"strings"
	"sync"
	"time"
)

var (
	ErrOTPInvalid       = errors.New("401 OTP_INVALID")
	ErrOTPAlreadyUsed   = errors.New("401 OTP_ALREADY_USED")
	ErrOTPExpired       = errors.New("401 OTP_EXPIRED")
	ErrOTPLocked        = errors.New("401 OTP_MAX_ATTEMPTS_EXCEEDED")
	ErrResendCooldown   = errors.New("429 OTP_RESEND_COOLDOWN")
	ErrRateLimitReached = errors.New("429 OTP_RATE_LIMIT_EXCEEDED")
)

const (
	OTPTTL            = 10 * time.Minute
	OTPMaxAttempts    = 5
	OTPResendCooldown = 60 * time.Second
	OTPMaxPer15Min    = 3
	OTPMaxPer24Hours  = 10
)

type OTPChallenge struct {
	ID            string
	Email         string
	CodeHMAC      []byte
	ExpiresAt     time.Time
	Attempts      int
	ConsumedAt    *time.Time
	InvalidatedAt *time.Time
	CreatedAt     time.Time
}

// ComputeOTPHMAC computes keyed HMAC-SHA256 using `SERVER_OTP_PEPPER` (never stored in DB).
func ComputeOTPHMAC(pepper []byte, canonicalEmail, challengeID, sixDigitCode string) []byte {
	mac := hmac.New(sha256.New, pepper)
	mac.Write([]byte(canonicalEmail))
	mac.Write([]byte(":"))
	mac.Write([]byte(challengeID))
	mac.Write([]byte(":"))
	mac.Write([]byte(sixDigitCode))
	return mac.Sum(nil)
}

// OTPService enforces keyed HMAC storage, atomic consumption, prior-challenge invalidation,
// 60s resend cooldown, and 3/15m + 10/24h rate limits (`T-022`, `P1-2`).
type OTPService struct {
	mu         sync.Mutex
	pepper     []byte
	nowFn      func() time.Time
	challenges map[string]*OTPChallenge
	sendTimes  map[string][]time.Time
}

func NewOTPService(pepper []byte, nowFn func() time.Time) *OTPService {
	if nowFn == nil {
		nowFn = time.Now
	}
	return &OTPService{
		pepper:     append([]byte(nil), pepper...),
		nowFn:      nowFn,
		challenges: make(map[string]*OTPChallenge),
		sendTimes:  make(map[string][]time.Time),
	}
}

func (s *OTPService) Issue(challengeID, email, sixDigitCode string) (*OTPChallenge, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	canon := strings.ToLower(strings.TrimSpace(email))
	now := s.nowFn().UTC()

	// Rolling rate limits.
	var last24h []time.Time
	var last15m int
	for _, ts := range s.sendTimes[canon] {
		if now.Sub(ts) < 24*time.Hour {
			last24h = append(last24h, ts)
			if now.Sub(ts) < 15*time.Minute {
				last15m++
			}
		}
	}
	if len(last24h) > 0 && now.Sub(last24h[len(last24h)-1]) < OTPResendCooldown {
		return nil, ErrResendCooldown
	}
	if last15m >= OTPMaxPer15Min || len(last24h) >= OTPMaxPer24Hours {
		return nil, ErrRateLimitReached
	}

	// Invalidate prior active challenges for this email on resend.
	for _, existing := range s.challenges {
		if existing.Email == canon && existing.ConsumedAt == nil && existing.InvalidatedAt == nil {
			t := now
			existing.InvalidatedAt = &t
		}
	}

	ch := &OTPChallenge{
		ID:        challengeID,
		Email:     canon,
		CodeHMAC:  ComputeOTPHMAC(s.pepper, canon, challengeID, sixDigitCode),
		ExpiresAt: now.Add(OTPTTL),
		CreatedAt: now,
	}
	s.challenges[challengeID] = ch
	s.sendTimes[canon] = append(last24h, now)
	return ch, nil
}

// VerifyAndConsume atomically validates & consumes an OTP challenge (safe under concurrent races).
func (s *OTPService) VerifyAndConsume(challengeID, email, sixDigitCode string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	canon := strings.ToLower(strings.TrimSpace(email))
	ch, ok := s.challenges[challengeID]
	if !ok || ch.Email != canon {
		return ErrOTPInvalid
	}
	if ch.ConsumedAt != nil || ch.InvalidatedAt != nil {
		return ErrOTPAlreadyUsed
	}
	now := s.nowFn().UTC()
	if !now.Before(ch.ExpiresAt) {
		return ErrOTPExpired
	}
	if ch.Attempts >= OTPMaxAttempts {
		return ErrOTPLocked
	}

	ch.Attempts++
	candidate := ComputeOTPHMAC(s.pepper, canon, challengeID, sixDigitCode)
	if !hmac.Equal(candidate, ch.CodeHMAC) {
		if ch.Attempts >= OTPMaxAttempts {
			return ErrOTPLocked
		}
		return ErrOTPInvalid
	}

	// Atomic single-use consumption (`UPDATE ... WHERE consumed_at IS NULL RETURNING`).
	t := now
	ch.ConsumedAt = &t
	return nil
}
