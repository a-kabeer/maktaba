package crypto

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"testing"
)

func TestVerifyCanonicalManifestAcceptsValidAndRejectsRollback(t *testing.T) {
	pub, priv, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	payload := []byte(`{"manifest_version":10}`)
	sum := sha256.Sum256(payload)
	digestHex := hex.EncodeToString(sum[:])
	sig := ed25519.Sign(priv, []byte(digestHex))

	env := SignatureEnvelope{
		KeyID:           "pub-2026-01",
		Algorithm:       "Ed25519",
		ManifestVersion: 10,
		PublishedAtUnix: 1000,
		ExpiresAtUnix:   2000,
		PayloadSHA256:   digestHex,
		SignatureB64:    base64.StdEncoding.EncodeToString(sig),
	}

	if err := VerifyCanonicalManifest(payload, env, pub, 1500, 9); err != nil {
		t.Fatalf("expected valid manifest, got: %v", err)
	}
	if err := VerifyCanonicalManifest(payload, env, pub, 1500, 11); err == nil {
		t.Fatalf("expected rollback rejection")
	}
	if err := VerifyCanonicalManifest(payload, env, pub, 2500, 9); err == nil {
		t.Fatalf("expected expired manifest rejection")
	}
	if err := VerifyCanonicalManifest(payload, env, pub, 2000, 9); err == nil {
		t.Fatalf("expected manifest to be expired at the exact expiry second")
	}
	if err := VerifyCanonicalManifest(payload, env, pub, 1500, 10); err == nil {
		t.Fatalf("expected equal manifest version to be rejected as non-advancing")
	}

	trusted := map[string]ed25519.PublicKey{"pub-2026-01": pub}
	if err := VerifyCanonicalManifestWithTrustBundle(payload, env, trusted, map[string]bool{"pub-2026-01": true}, 1500, 9); err == nil {
		t.Fatalf("expected revoked key rejection")
	}
	if err := VerifyCanonicalManifestWithTrustBundle(payload, env, trusted, map[string]bool{}, 1500, 9); err != nil {
		t.Fatalf("expected trust bundle verification to succeed, got: %v", err)
	}
}
