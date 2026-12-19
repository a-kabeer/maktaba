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
}
