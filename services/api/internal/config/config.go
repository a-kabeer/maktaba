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
		ListenAddr:            envOrDefault("API_LISTEN_ADDR", ":8080"),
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
