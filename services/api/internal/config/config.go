package config

import (
	"errors"
	"os"
	"strings"
)

// Config holds validated backend runtime configuration for Maktabatul Kabeer.
type Config struct {
	Env                   string
	ListenAddr            string
	CORSAllowedOrigins    []string
	SearchBinary          string
	TantivyIndexDir       string
	AppDomain             string
	DatabaseURL           string
	ServerOTPPepper       string
	BackupTombstonePepper string
	JWTPrivateKeyB64      string
	JWTKeyID              string
	ObjectStorageMode     string
	LocalCaddyBaseURL     string
	R2BucketName          string
	AppleBundleID         string
	GoogleClientIDs       []string
}

// Load reads environment variables and fails closed if mandatory production secrets are missing.
func Load() (Config, error) {
	cfg := Config{
		Env:                   envOrDefault("APP_ENV", "development"),
		ListenAddr:            envOrDefault("API_LISTEN_ADDR", ":8082"),
		SearchBinary:          envOrDefault("TANTIVY_SEARCH_BIN", "maktaba-search"),
		TantivyIndexDir:       envOrDefault("TANTIVY_INDEX_DIR", "./data/books/tantivy_index/passages"),
		AppDomain:             envOrDefault("APP_DOMAIN", "maktabatulkabeer.example.org"),
		DatabaseURL:           os.Getenv("DATABASE_URL"),
		ServerOTPPepper:       os.Getenv("SERVER_OTP_PEPPER"),
		BackupTombstonePepper: os.Getenv("BACKUP_TOMBSTONE_PEPPER"),
		JWTPrivateKeyB64:      os.Getenv("JWT_ED25519_PRIVATE_KEY_B64"),
		JWTKeyID:              envOrDefault("JWT_KEY_ID", "api-2026-01"),
		ObjectStorageMode:     envOrDefault("OBJECT_STORAGE_MODE", "local_caddy"),
		LocalCaddyBaseURL:     envOrDefault("LOCAL_CADDY_BASE_URL", "http://localhost:8090"),
		R2BucketName:          os.Getenv("R2_BUCKET_NAME"),
		AppleBundleID:         envOrDefault("APPLE_OAUTH_BUNDLE_ID", "com.maktabatulkabeer.app"),
	}

	if raw := strings.TrimSpace(os.Getenv("GOOGLE_OAUTH_CLIENT_IDS")); raw != "" {
		for _, id := range strings.Split(raw, ",") {
			if trimmed := strings.TrimSpace(id); trimmed != "" {
				cfg.GoogleClientIDs = append(cfg.GoogleClientIDs, trimmed)
			}
		}
	}
	if raw := strings.TrimSpace(os.Getenv("CORS_ALLOWED_ORIGINS")); raw != "" {
		for _, origin := range strings.Split(raw, ",") {
			if trimmed := strings.TrimSpace(origin); trimmed != "" {
				cfg.CORSAllowedOrigins = append(cfg.CORSAllowedOrigins, trimmed)
			}
		}
	} else if cfg.Env == "development" {
		// Local development remains convenient. Production must configure exact
		// origins explicitly; wildcard CORS is never enabled there by default.
		cfg.CORSAllowedOrigins = []string{"*"}
	}
	if containsString(cfg.CORSAllowedOrigins, "*") && len(cfg.CORSAllowedOrigins) != 1 {
		return Config{}, errors.New("CORS_ALLOWED_ORIGINS cannot combine '*' with explicit origins")
	}
	if cfg.Env == "production" && containsString(cfg.CORSAllowedOrigins, "*") {
		return Config{}, errors.New("production CORS_ALLOWED_ORIGINS must list exact origins; wildcard is not allowed")
	}

	if cfg.DatabaseURL == "" {
		return Config{}, errors.New("DATABASE_URL is required")
	}
	if cfg.Env == "production" {
		if cfg.ServerOTPPepper == "" || cfg.BackupTombstonePepper == "" || cfg.JWTPrivateKeyB64 == "" {
			return Config{}, errors.New("cryptographic secrets are required in production")
		}
	}
	return cfg, nil
}

func envOrDefault(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func containsString(values []string, want string) bool {
	for _, value := range values {
		if value == want {
			return true
		}
	}
	return false
}
