package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

type IndexAttestationPayload struct {
	SchemaVersion   string            `json:"schema_version"`
	PublicOnly      bool              `json:"public_only"`
	Generation      uint64            `json:"generation"`
	ManifestVersion uint64            `json:"manifest_version"`
	CatalogDBSHA256 string            `json:"catalog_db_sha256"`
	MetaJSONSHA256  string            `json:"meta_json_sha256"`
	SegmentHashes   map[string]string `json:"segment_hashes"`
	BookCount       int               `json:"book_count"`
	DocCount        int64             `json:"doc_count"`
	Opstamp         uint64            `json:"opstamp"`
	BuiltAtUTC      string            `json:"built_at_utc"`
}

type IndexAttestationSignature struct {
	KeyID         string `json:"key_id"`
	Algorithm     string `json:"algorithm"`
	PayloadSHA256 string `json:"payload_sha256"`
	SignatureB64  string `json:"signature_b64"`
}

type attestationCacheKey struct {
	booksRoot    string
	indexDir     string
	manifestSize int64
	manifestMod  time.Time
	catalogSize  int64
	catalogMod   time.Time
	metaSize     int64
	metaMod      time.Time
	attSize      int64
	attMod       time.Time
	sigSize      int64
	sigMod       time.Time
}

// IndexAttestationVerifier caches the expensive full-segment cryptographic
// verification result per immutable generation so individual search requests
// do zero hashing. Fails closed on ANY missing/invalid/stale attestation.
type IndexAttestationVerifier struct {
	mu       sync.RWMutex
	lastKey  attestationCacheKey
	verified bool
	reason   string
}

var globalIndexAttestation = &IndexAttestationVerifier{}

func (v *IndexAttestationVerifier) Status() (bool, string) {
	v.mu.RLock()
	defer v.mu.RUnlock()
	return v.verified, v.reason
}

func (v *IndexAttestationVerifier) IsVerifiedFastPath(booksRoot, indexDir string, manifestVersion uint64, publicBookCount int) bool {
	if publicBookCount <= 0 {
		return false
	}
	attPath := filepath.Join(indexDir, "index-attestation.json")
	sigPath := filepath.Join(indexDir, "index-attestation.sig")
	metaPath := filepath.Join(indexDir, "meta.json")
	manPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	catPath := filepath.Join(booksRoot, "catalog", "catalog.db")

	manS, manM := statSig(manPath)
	catS, catM := statSig(catPath)
	metaS, metaM := statSig(metaPath)
	attS, attM := statSig(attPath)
	sigS, sigM := statSig(sigPath)

	key := attestationCacheKey{
		booksRoot:    booksRoot,
		indexDir:     indexDir,
		manifestSize: manS, manifestMod: manM,
		catalogSize: catS, catalogMod: catM,
		metaSize: metaS, metaMod: metaM,
		attSize: attS, attMod: attM,
		sigSize: sigS, sigMod: sigM,
	}

	v.mu.RLock()
	if v.lastKey == key {
		ok := v.verified
		v.mu.RUnlock()
		return ok
	}
	v.mu.RUnlock()

	err := verifyIndexAttestationFiles(attPath, sigPath, metaPath, catPath, indexDir, manifestVersion)

	v.mu.Lock()
	v.lastKey = key
	if err != nil {
		v.verified = false
		v.reason = err.Error()
	} else {
		v.verified = true
		v.reason = "verified"
	}
	ok := v.verified
	v.mu.Unlock()
	return ok
}

func loadAttestationTrustBundle() (map[string]ed25519.PublicKey, error) {
	raw := strings.TrimSpace(os.Getenv("INDEX_ATTESTATION_TRUST_BUNDLE"))
	if raw == "" {
		return nil, errors.New("INDEX_ATTESTATION_TRUST_BUNDLE not configured")
	}
	var m map[string]string
	if err := json.Unmarshal([]byte(raw), &m); err != nil {
		return nil, fmt.Errorf("invalid trust bundle JSON: %w", err)
	}
	out := make(map[string]ed25519.PublicKey, len(m))
	for kid, b64 := range m {
		pub, err := base64.StdEncoding.DecodeString(strings.TrimSpace(b64))
		if err != nil || len(pub) != ed25519.PublicKeySize {
			return nil, fmt.Errorf("invalid Ed25519 public key for %q", kid)
		}
		out[kid] = ed25519.PublicKey(pub)
	}
	if len(out) == 0 {
		return nil, errors.New("trust bundle is empty")
	}
	return out, nil
}

func verifyIndexAttestationFiles(attPath, sigPath, metaPath, catPath, indexDir string, manifestVersion uint64) error {
	trust, err := loadAttestationTrustBundle()
	if err != nil {
		return err
	}
	attBytes, err := os.ReadFile(attPath)
	if err != nil {
		return fmt.Errorf("missing attestation: %w", err)
	}
	sigBytes, err := os.ReadFile(sigPath)
	if err != nil {
		return fmt.Errorf("missing attestation signature: %w", err)
	}
	var sig IndexAttestationSignature
	if err := json.Unmarshal(sigBytes, &sig); err != nil {
		return fmt.Errorf("invalid signature envelope: %w", err)
	}
	if sig.Algorithm != "Ed25519" {
		return fmt.Errorf("unsupported signature algorithm: %s", sig.Algorithm)
	}
	pub, ok := trust[sig.KeyID]
	if !ok {
		return fmt.Errorf("untrusted key_id: %s", sig.KeyID)
	}
	sum := sha256.Sum256(attBytes)
	gotPayloadSHA := hex.EncodeToString(sum[:])
	if sig.PayloadSHA256 != gotPayloadSHA {
		return errors.New("attestation payload_sha256 mismatch")
	}
	sigRaw, err := base64.StdEncoding.DecodeString(sig.SignatureB64)
	if err != nil || len(sigRaw) != ed25519.SignatureSize {
		return errors.New("malformed Ed25519 signature")
	}
	if !ed25519.Verify(pub, attBytes, sigRaw) {
		return errors.New("Ed25519 signature verification failed")
	}

	var payload IndexAttestationPayload
	if err := json.Unmarshal(attBytes, &payload); err != nil {
		return fmt.Errorf("invalid attestation payload: %w", err)
	}
	if payload.SchemaVersion != "index-attestation-v1" {
		return fmt.Errorf("unsupported schema_version: %s", payload.SchemaVersion)
	}
	if !payload.PublicOnly {
		return errors.New("index attestation is not marked public_only")
	}
	if payload.ManifestVersion != manifestVersion {
		return fmt.Errorf("stale manifest_version: got %d want %d", payload.ManifestVersion, manifestVersion)
	}
	if payload.CatalogDBSHA256 == "" || payload.MetaJSONSHA256 == "" || len(payload.SegmentHashes) == 0 {
		return errors.New("incomplete attestation hashes")
	}
	if _, ok := verifyCacheFileSHA256(catPath, payload.CatalogDBSHA256); !ok {
		return errors.New("catalog.db sha256 mismatch")
	}
	if _, ok := verifyCacheFileSHA256(metaPath, payload.MetaJSONSHA256); !ok {
		return errors.New("meta.json sha256 mismatch")
	}

	// Verify EVERY immutable segment file on disk matches the attested hash map
	// and that no unexpected segment files were injected.
	entries, err := os.ReadDir(indexDir)
	if err != nil {
		return err
	}
	onDisk := make([]string, 0, len(entries))
	for _, ent := range entries {
		if ent.IsDir() {
			continue
		}
		name := ent.Name()
		if name == "meta.json" || name == "index-attestation.json" || name == "index-attestation.sig" || strings.HasPrefix(name, ".tantivy-") {
			continue
		}
		onDisk = append(onDisk, name)
	}
	sort.Strings(onDisk)
	if len(onDisk) != len(payload.SegmentHashes) {
		return fmt.Errorf("segment file count mismatch: disk=%d attested=%d", len(onDisk), len(payload.SegmentHashes))
	}
	for _, name := range onDisk {
		wantHex, exists := payload.SegmentHashes[name]
		if !exists {
			return fmt.Errorf("unattested segment file present: %s", name)
		}
		if _, ok := verifyCacheFileSHA256(filepath.Join(indexDir, name), wantHex); !ok {
			return fmt.Errorf("segment file sha256 mismatch: %s", name)
		}
	}
	return nil
}

func attSHA256FileHex(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}
