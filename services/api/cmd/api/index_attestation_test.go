package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func setupAttestedTestFixture(t *testing.T) (booksRoot, indexDir string, priv ed25519.PrivateKey, pubB64 string, manifestVersion uint64) {
	t.Helper()
	booksRoot = t.TempDir()
	indexDir = filepath.Join(booksRoot, "tantivy_index", "passages")
	for _, d := range []string{
		indexDir,
		filepath.Join(booksRoot, "manifests"),
		filepath.Join(booksRoot, "catalog"),
	} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	manifestVersion = 42
	if err := os.WriteFile(filepath.Join(booksRoot, "manifests", "catalog-v1.json"), []byte(`{"manifest_version":42,"books":[]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	catPath := filepath.Join(booksRoot, "catalog", "catalog.db")
	if err := os.WriteFile(catPath, []byte("catalog-db-v42"), 0o600); err != nil {
		t.Fatal(err)
	}
	metaPath := filepath.Join(indexDir, "meta.json")
	if err := os.WriteFile(metaPath, []byte(`{"opstamp":10}`), 0o600); err != nil {
		t.Fatal(err)
	}
	segPath := filepath.Join(indexDir, "seg0.idx")
	if err := os.WriteFile(segPath, []byte("segment-0-immutable-bytes"), 0o600); err != nil {
		t.Fatal(err)
	}

	pub, privKey, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	priv = privKey
	pubB64 = base64.StdEncoding.EncodeToString(pub)

	writeAttestation := func() {
		catSHA, _ := attSHA256FileHex(catPath)
		metaSHA, _ := attSHA256FileHex(metaPath)
		segSHA, _ := attSHA256FileHex(segPath)
		payload := IndexAttestationPayload{
			SchemaVersion:   "index-attestation-v1",
			PublicOnly:      true,
			Generation:      manifestVersion,
			ManifestVersion: manifestVersion,
			CatalogDBSHA256: catSHA,
			MetaJSONSHA256:  metaSHA,
			SegmentHashes:   map[string]string{"seg0.idx": segSHA},
			BookCount:       1,
			DocCount:        10,
			Opstamp:         10,
			BuiltAtUTC:      "2027-01-02T00:00:00Z",
		}
		attBytes, _ := json.Marshal(payload)
		if err := os.WriteFile(filepath.Join(indexDir, "index-attestation.json"), attBytes, 0o600); err != nil {
			t.Fatal(err)
		}
		sig := ed25519.Sign(priv, attBytes)
		payloadSHA, _ := attSHA256FileHex(filepath.Join(indexDir, "index-attestation.json"))
		env := IndexAttestationSignature{
			KeyID:         "test-key-1",
			Algorithm:     "Ed25519",
			PayloadSHA256: payloadSHA,
			SignatureB64:  base64.StdEncoding.EncodeToString(sig),
		}
		sigBytes, _ := json.Marshal(env)
		if err := os.WriteFile(filepath.Join(indexDir, "index-attestation.sig"), sigBytes, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	writeAttestation()
	return booksRoot, indexDir, priv, pubB64, manifestVersion
}

func TestIndexAttestationFastPathAndFailClosedCases(t *testing.T) {
	booksRoot, indexDir, _, pubB64, ver := setupAttestedTestFixture(t)
	bundle, _ := json.Marshal(map[string]string{"test-key-1": pubB64})

	// 1. Missing trust bundle MUST fail closed.
	t.Setenv("INDEX_ATTESTATION_TRUST_BUNDLE", "")
	v := &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		t.Fatalf("expected fail-closed without trust bundle")
	}

	// 2. Valid attestation + segment hashes -> ENABLED.
	t.Setenv("INDEX_ATTESTATION_TRUST_BUNDLE", string(bundle))
	v = &IndexAttestationVerifier{}
	if !v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		_, reason := v.Status()
		t.Fatalf("expected verified fast path, got reason=%q", reason)
	}

	// 3. Empty public allowlist (0 books) -> MUST fail closed (never unrestricted search).
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 0) {
		t.Fatalf("expected fail-closed on empty public allowlist")
	}

	// 4. Stale manifest_version (rights change) -> MUST fail closed.
	v = &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver+1, 1) {
		t.Fatalf("expected fail-closed on stale manifest_version")
	}

	// 5. Tampered segment file -> MUST fail closed.
	segPath := filepath.Join(indexDir, "seg0.idx")
	origSeg, _ := os.ReadFile(segPath)
	_ = os.WriteFile(segPath, []byte("TAMPERED"), 0o600)
	v = &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		t.Fatalf("expected fail-closed on tampered segment file")
	}
	_ = os.WriteFile(segPath, origSeg, 0o600)

	// 6. Unexpected injected segment file -> MUST fail closed.
	extraPath := filepath.Join(indexDir, "evil.idx")
	_ = os.WriteFile(extraPath, []byte("evil"), 0o600)
	v = &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		t.Fatalf("expected fail-closed on injected extra segment file")
	}
	_ = os.Remove(extraPath)

	// 7. Tampered catalog.db -> MUST fail closed.
	catPath := filepath.Join(booksRoot, "catalog", "catalog.db")
	origCat, _ := os.ReadFile(catPath)
	_ = os.WriteFile(catPath, []byte("MODIFIED-RIGHTS"), 0o600)
	v = &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		t.Fatalf("expected fail-closed on tampered catalog.db")
	}
	_ = os.WriteFile(catPath, origCat, 0o600)

	// 8. Tampered signature -> MUST fail closed.
	sigPath := filepath.Join(indexDir, "index-attestation.sig")
	var env IndexAttestationSignature
	rawSig, _ := os.ReadFile(sigPath)
	_ = json.Unmarshal(rawSig, &env)
	env.SignatureB64 = base64.StdEncoding.EncodeToString(make([]byte, ed25519.SignatureSize))
	badSig, _ := json.Marshal(env)
	_ = os.WriteFile(sigPath, badSig, 0o600)
	v = &IndexAttestationVerifier{}
	if v.IsVerifiedFastPath(booksRoot, indexDir, ver, 1) {
		t.Fatalf("expected fail-closed on invalid Ed25519 signature")
	}
}
