package auth

import (
	"errors"
	"strings"
	"time"
)

// OAuthProvider identifies supported federated sign-in providers (`MKB-38` / `F-121`).
type OAuthProvider string

const (
	OAuthGoogle OAuthProvider = "google"
	OAuthApple  OAuthProvider = "apple"
)

var (
	ErrOAuthUnsupportedProvider = errors.New("unsupported oauth provider")
	ErrOAuthInvalidIssuer       = errors.New("invalid oauth issuer")
	ErrOAuthInvalidAudience     = errors.New("invalid oauth audience")
	ErrOAuthTokenExpired        = errors.New("oauth token expired")
	ErrOAuthMissingSubject      = errors.New("oauth token missing subject")
	ErrOAuthEmailUnverified     = errors.New("oauth email is not verified")
	ErrOAuthNotConfigured       = errors.New("oauth provider audiences not configured")
)

// OAuthClaims holds normalized claims extracted AFTER cryptographic JWT signature
// verification (JWKS RS256/ES256). Never construct from an unverified token.
type OAuthClaims struct {
	Provider      OAuthProvider
	Issuer        string
	Audience      string
	Subject       string
	Email         string
	EmailVerified bool
	IssuedAt      time.Time
	ExpiresAt     time.Time
}

// OAuthPolicy defines server-side allowlisted audiences for Google and Apple.
type OAuthPolicy struct {
	GoogleClientIDs []string
	AppleBundleID   string
}

// ValidateOAuthClaims enforces strict issuer, audience, expiry, subject, and
// verified-email checks before allowing Gate 1 account linking.
func ValidateOAuthClaims(claims OAuthClaims, policy OAuthPolicy, now time.Time) error {
	now = now.UTC()
	iss := strings.TrimSpace(claims.Issuer)
	aud := strings.TrimSpace(claims.Audience)

	switch claims.Provider {
	case OAuthGoogle:
		if len(policy.GoogleClientIDs) == 0 {
			return ErrOAuthNotConfigured
		}
		if iss != "https://accounts.google.com" && iss != "accounts.google.com" {
			return ErrOAuthInvalidIssuer
		}
		if !containsTrimmed(policy.GoogleClientIDs, aud) {
			return ErrOAuthInvalidAudience
		}
	case OAuthApple:
		if strings.TrimSpace(policy.AppleBundleID) == "" {
			return ErrOAuthNotConfigured
		}
		if iss != "https://appleid.apple.com" {
			return ErrOAuthInvalidIssuer
		}
		if aud != strings.TrimSpace(policy.AppleBundleID) {
			return ErrOAuthInvalidAudience
		}
	default:
		return ErrOAuthUnsupportedProvider
	}

	if strings.TrimSpace(claims.Subject) == "" {
		return ErrOAuthMissingSubject
	}
	if !claims.EmailVerified || strings.TrimSpace(claims.Email) == "" {
		return ErrOAuthEmailUnverified
	}
	if claims.ExpiresAt.IsZero() || !claims.ExpiresAt.UTC().After(now) {
		return ErrOAuthTokenExpired
	}
	return nil
}

func containsTrimmed(list []string, target string) bool {
	if target == "" {
		return false
	}
	for _, item := range list {
		if strings.TrimSpace(item) == target {
			return true
		}
	}
	return false
}
