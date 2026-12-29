package auth

import (
	"errors"
	"testing"
	"time"
)

func TestValidateOAuthClaimsStrictChecks(t *testing.T) {
	now := time.Date(2026, 12, 29, 12, 0, 0, 0, time.UTC)
	policy := OAuthPolicy{
		GoogleClientIDs: []string{"google-client-1.apps.googleusercontent.com"},
		AppleBundleID:   "com.maktabatulkabeer.app",
	}

	t.Run("accepts valid Google claims", func(t *testing.T) {
		err := ValidateOAuthClaims(OAuthClaims{
			Provider:      OAuthGoogle,
			Issuer:        "https://accounts.google.com",
			Audience:      "google-client-1.apps.googleusercontent.com",
			Subject:       "sub-123",
			Email:         "user@example.org",
			EmailVerified: true,
			IssuedAt:      now.Add(-time.Minute),
			ExpiresAt:     now.Add(10 * time.Minute),
		}, policy, now)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
	})

	t.Run("accepts valid Apple claims", func(t *testing.T) {
		err := ValidateOAuthClaims(OAuthClaims{
			Provider:      OAuthApple,
			Issuer:        "https://appleid.apple.com",
			Audience:      "com.maktabatulkabeer.app",
			Subject:       "apple-sub-1",
			Email:         "user@privaterelay.appleid.com",
			EmailVerified: true,
			IssuedAt:      now.Add(-time.Minute),
			ExpiresAt:     now.Add(10 * time.Minute),
		}, policy, now)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
	})

	t.Run("rejects wrong audience, issuer, unverified email, and expired token", func(t *testing.T) {
		cases := []struct {
			name   string
			claims OAuthClaims
			want   error
		}{
			{
				name: "bad issuer",
				claims: OAuthClaims{
					Provider: OAuthGoogle, Issuer: "https://evil.example",
					Audience: "google-client-1.apps.googleusercontent.com",
					Subject: "s", Email: "u@example.org", EmailVerified: true,
					ExpiresAt: now.Add(time.Minute),
				},
				want: ErrOAuthInvalidIssuer,
			},
			{
				name: "bad audience",
				claims: OAuthClaims{
					Provider: OAuthApple, Issuer: "https://appleid.apple.com",
					Audience: "com.other.app",
					Subject: "s", Email: "u@example.org", EmailVerified: true,
					ExpiresAt: now.Add(time.Minute),
				},
				want: ErrOAuthInvalidAudience,
			},
			{
				name: "unverified email",
				claims: OAuthClaims{
					Provider: OAuthGoogle, Issuer: "https://accounts.google.com",
					Audience: "google-client-1.apps.googleusercontent.com",
					Subject: "s", Email: "u@example.org", EmailVerified: false,
					ExpiresAt: now.Add(time.Minute),
				},
				want: ErrOAuthEmailUnverified,
			},
			{
				name: "expired token",
				claims: OAuthClaims{
					Provider: OAuthGoogle, Issuer: "https://accounts.google.com",
					Audience: "google-client-1.apps.googleusercontent.com",
					Subject: "s", Email: "u@example.org", EmailVerified: true,
					ExpiresAt: now.Add(-time.Second),
				},
				want: ErrOAuthTokenExpired,
			},
		}
		for _, tc := range cases {
			t.Run(tc.name, func(t *testing.T) {
				if err := ValidateOAuthClaims(tc.claims, policy, now); !errors.Is(err, tc.want) {
					t.Fatalf("got %v, want %v", err, tc.want)
				}
			})
		}
	})

	t.Run("fails closed when provider audience is unconfigured", func(t *testing.T) {
		err := ValidateOAuthClaims(OAuthClaims{
			Provider: OAuthGoogle, Issuer: "https://accounts.google.com",
			Audience: "any", Subject: "s", Email: "u@example.org",
			EmailVerified: true, ExpiresAt: now.Add(time.Minute),
		}, OAuthPolicy{}, now)
		if !errors.Is(err, ErrOAuthNotConfigured) {
			t.Fatalf("got %v, want ErrOAuthNotConfigured", err)
		}
	})
}
