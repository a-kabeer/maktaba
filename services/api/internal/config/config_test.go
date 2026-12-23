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
