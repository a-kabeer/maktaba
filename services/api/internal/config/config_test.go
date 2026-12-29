package config

import "testing"

func TestLoadRejectsWildcardCORSInProduction(t *testing.T) {
	t.Setenv("APP_ENV", "production")
	t.Setenv("DATABASE_URL", "postgres://test:test@localhost:5432/test?sslmode=disable")
	t.Setenv("SERVER_OTP_PEPPER", "test-otp-pepper")
	t.Setenv("BACKUP_TOMBSTONE_PEPPER", "test-tombstone-pepper")
	t.Setenv("JWT_ED25519_PRIVATE_KEY_B64", "test-key-material")
	t.Setenv("CORS_ALLOWED_ORIGINS", "*")

	if _, err := Load(); err == nil {
		t.Fatal("Load() accepted wildcard CORS in production")
	}
}

func TestLoadParsesExactCORSOrigins(t *testing.T) {
	t.Setenv("APP_ENV", "production")
	t.Setenv("DATABASE_URL", "postgres://test:test@localhost:5432/test?sslmode=disable")
	t.Setenv("SERVER_OTP_PEPPER", "test-otp-pepper")
	t.Setenv("BACKUP_TOMBSTONE_PEPPER", "test-tombstone-pepper")
	t.Setenv("JWT_ED25519_PRIVATE_KEY_B64", "test-key-material")
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://reader.example.org, https://desktop.example.org ")

	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load() returned error: %v", err)
	}
	if len(cfg.CORSAllowedOrigins) != 2 || cfg.CORSAllowedOrigins[0] != "https://reader.example.org" || cfg.CORSAllowedOrigins[1] != "https://desktop.example.org" {
		t.Fatalf("CORS origins = %#v", cfg.CORSAllowedOrigins)
	}
}

func TestLoadProductionComposeContract(t *testing.T) {
	t.Setenv("APP_ENV", "production")
	t.Setenv("API_LISTEN_ADDR", ":8082")
	t.Setenv("APP_DOMAIN", "api.maktabatulkabeer.test")
	t.Setenv("DATABASE_URL", "postgres://maktaba:secret@postgres:5432/maktaba?sslmode=disable")
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://maktabatulkabeer.test")
	t.Setenv("TANTIVY_SEARCH_BIN", "/usr/local/bin/maktaba-search")
	t.Setenv("TANTIVY_INDEX_DIR", "/srv/maktaba/index/passages")
	t.Setenv("SERVER_OTP_PEPPER", "0123456789abcdef0123456789abcdef")
	t.Setenv("BACKUP_TOMBSTONE_PEPPER", "fedcba9876543210fedcba9876543210")
	t.Setenv("JWT_ED25519_PRIVATE_KEY_B64", "dGVzdC1lZDI1NTE5LXByaXZhdGUta2V5")
	t.Setenv("JWT_KEY_ID", "jwt-prod-2026-01")

	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load() failed for production compose contract: %v", err)
	}
	if cfg.ListenAddr != ":8082" {
		t.Fatalf("ListenAddr = %q, want :8082", cfg.ListenAddr)
	}
	if cfg.SearchBinary != "/usr/local/bin/maktaba-search" {
		t.Fatalf("SearchBinary = %q, want /usr/local/bin/maktaba-search", cfg.SearchBinary)
	}
	if cfg.TantivyIndexDir != "/srv/maktaba/index/passages" {
		t.Fatalf("TantivyIndexDir = %q, want /srv/maktaba/index/passages", cfg.TantivyIndexDir)
	}
	if cfg.JWTKeyID != "jwt-prod-2026-01" {
		t.Fatalf("JWTKeyID = %q, want jwt-prod-2026-01", cfg.JWTKeyID)
	}
}

func TestLoadSMTPConfiguration(t *testing.T) {
	t.Setenv("APP_ENV", "production")
	t.Setenv("DATABASE_URL", "postgres://test:test@localhost:5432/test?sslmode=disable")
	t.Setenv("SERVER_OTP_PEPPER", "0123456789abcdef0123456789abcdef")
	t.Setenv("BACKUP_TOMBSTONE_PEPPER", "fedcba9876543210fedcba9876543210")
	t.Setenv("JWT_ED25519_PRIVATE_KEY_B64", "dGVzdC1lZDI1NTE5LXByaXZhdGUta2V5")
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://maktabatul-kabeer.vercel.app")

	// Partial SMTP configuration must fail closed.
	t.Setenv("SMTP_HOST", "smtp.gmail.com")
	if _, err := Load(); err == nil {
		t.Fatal("Load() accepted incomplete SMTP configuration")
	}

	// Full Gmail STARTTLS configuration with display name must pass.
	t.Setenv("SMTP_PORT", "587")
	t.Setenv("SMTP_USER", "sender@gmail.com")
	t.Setenv("SMTP_PASS", "abcd-efgh-ijkl-mnop")
	t.Setenv("EMAIL_FROM", "Maktabatul Kabeer <sender@gmail.com>")
	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load() failed with valid Gmail SMTP config: %v", err)
	}
	if !cfg.SMTPConfigured() {
		t.Fatal("expected cfg.SMTPConfigured() == true")
	}
}
