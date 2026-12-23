package crypto

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
)

// SignatureEnvelope represents the detached RFC 8785 + Ed25519 manifest signature.
type SignatureEnvelope struct {
	KeyID           string `json:"key_id"`
	Algorithm       string `json:"algorithm"`
	ManifestVersion uint64 `json:"manifest_version"`
	PublishedAtUnix int64  `json:"published_at_unix"`
	ExpiresAtUnix   int64  `json:"expires_at_unix"`
	PayloadSHA256   string `json:"payload_sha256"`
	SignatureB64    string `json:"signature_b64"`
}

// VerifyCanonicalManifestWithTrustBundle verifies an RFC 8785 JCS-canonicalized JSON payload
// against a trusted key set, revoked key list, freshness window, and monotonic anti-rollback state.
func VerifyCanonicalManifestWithTrustBundle(
	canonicalJSON []byte,
	env SignatureEnvelope,
	trustedKeys map[string]ed25519.PublicKey,
	revokedKeyIDs map[string]bool,
	nowUnix int64,
	highestVerifiedVersion uint64,
) error {
	if revokedKeyIDs[env.KeyID] {
		return errors.New("manifest signing key revoked")
	}
	pubKey, ok := trustedKeys[env.KeyID]
	if !ok {
		return errors.New("unknown manifest signing key")
	}
	return VerifyCanonicalManifest(canonicalJSON, env, pubKey, nowUnix, highestVerifiedVersion)
}

// VerifyCanonicalManifest verifies an RFC 8785 JCS-canonicalized JSON payload against Ed25519.
func VerifyCanonicalManifest(
	canonicalJSON []byte,
	env SignatureEnvelope,
	pubKey ed25519.PublicKey,
	nowUnix int64,
	highestVerifiedVersion uint64,
) error {
	if env.Algorithm != "Ed25519" {
		return errors.New("unsupported manifest signature algorithm")
	}
	// expires_at is exclusive: a manifest is invalid at the exact expiry second.
	if nowUnix >= env.ExpiresAtUnix {
		return errors.New("manifest expired")
	}
	// Refreshes must strictly advance the monotonic version, not merely match it.
	if env.ManifestVersion <= highestVerifiedVersion {
		return errors.New("manifest rollback rejected")
	}
	sum := sha256.Sum256(canonicalJSON)
	digestHex := hex.EncodeToString(sum[:])
	if digestHex != env.PayloadSHA256 {
		return errors.New("payload sha256 mismatch")
	}
	sig, err := base64.StdEncoding.DecodeString(env.SignatureB64)
	if err != nil {
		return err
	}
	if !ed25519.Verify(pubKey, []byte(digestHex), sig) {
		return errors.New("invalid ed25519 signature")
	}
	return nil
}
