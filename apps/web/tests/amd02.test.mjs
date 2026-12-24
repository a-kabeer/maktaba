import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import test from 'node:test';
import {
  canonicalizeJcs,
  evaluateAmd02PrintVerification,
  MonotonicManifestVersionStore,
  parseTrustBundleFromEnv,
  verifySignedCatalogManifest,
} from '../src/lib/amd02.ts';

function generateSignedFixture(overrides = {}) {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
  const spkiDer = publicKey.export({ type: 'spki', format: 'der' });
  const rawPubKey = spkiDer.subarray(spkiDer.length - 32);

  const manifest = {
    manifest_version: 8,
    catalog_db: {
      url: 'https://example.org/catalog.db.zst',
      sha256_zst: 'a'.repeat(64),
      sha256_raw: 'b'.repeat(64),
      compressed_bytes: 100,
      uncompressed_bytes: 200,
    },
    books: [
      {
        book_id: 'sample-ar-001',
        edition_id: 'ed-1',
        version: 1,
        book_format: 'unicode',
        is_print_verified: true,
        db_artifact: null,
        pdf_artifact: null,
      },
    ],
  };

  const canonical = canonicalizeJcs(manifest);
  const digestHex = crypto.createHash('sha256').update(canonical, 'utf8').digest('hex');
  const sigBytes = crypto.sign(null, Buffer.from(digestHex, 'utf8'), privateKey);

  const signature = {
    key_id: 'pub-2026-web',
    algorithm: 'Ed25519',
    manifest_version: 8,
    published_at_unix: 1000,
    expires_at_unix: 2000,
    payload_sha256: digestHex,
    signature_b64: sigBytes.toString('base64'),
    ...overrides,
  };

  const trustBundle = {
    trustedKeys: {
      'pub-2026-web': rawPubKey.toString('hex'),
    },
    revokedKeyIds: [],
  };

  return { manifest, signature, trustBundle };
}

test('W-03 verifies valid Ed25519 signed catalog manifest with hex public key', async () => {
  const { manifest, signature, trustBundle } = generateSignedFixture();
  const result = await verifySignedCatalogManifest(
    { manifest, signature },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 7 },
  );

  assert.equal(result.verified, true);
  if (result.verified) {
    assert.equal(result.keyId, 'pub-2026-web');
    assert.equal(result.manifestVersion, 8);
  }
});

test('W-03 fails closed on expired, rollback, revoked key, empty trust bundle, and tampered payload', async () => {
  const { manifest, signature, trustBundle } = generateSignedFixture();

  const expired = await verifySignedCatalogManifest(
    { manifest, signature },
    trustBundle,
    { nowUnix: 2000, highestVerifiedVersion: 7 },
  );
  assert.equal(expired.verified, false);
  assert.equal(expired.failure, 'expired');

  const rollback = await verifySignedCatalogManifest(
    { manifest, signature },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 8 },
  );
  assert.equal(rollback.verified, false);
  assert.equal(rollback.failure, 'rollback_rejected');

  const revoked = await verifySignedCatalogManifest(
    { manifest, signature },
    { ...trustBundle, revokedKeyIds: ['pub-2026-web'] },
    { nowUnix: 1500, highestVerifiedVersion: 7 },
  );
  assert.equal(revoked.verified, false);
  assert.equal(revoked.failure, 'revoked_key');

  const emptyTrust = await verifySignedCatalogManifest(
    { manifest, signature },
    parseTrustBundleFromEnv('{malformed-json'),
    { nowUnix: 1500, highestVerifiedVersion: 7 },
  );
  assert.equal(emptyTrust.verified, false);
  assert.equal(emptyTrust.failure, 'unknown_key');

  const tampered = await verifySignedCatalogManifest(
    {
      manifest: { ...manifest, books: [] },
      signature,
    },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 7 },
  );
  assert.equal(tampered.verified, false);
  assert.equal(tampered.failure, 'payload_digest_mismatch');
});

test('W-03 enforces all 6 fail-closed AMD-02 print verification conditions', () => {
  const validInput = {
    manifestSignatureVerified: true,
    catalogIsPrintVerified: true,
    bookMetaIsPrintVerified: true,
    catalogBookId: 'sample-ar-001',
    catalogEditionId: 'ed-1',
    bookMetaBookId: 'sample-ar-001',
    bookMetaEditionId: 'ed-1',
    editionLabel: 'الطبعة الأولى',
    publisherId: 'pub-kabeer',
    sourceHash: 'd'.repeat(64),
  };

  assert.equal(evaluateAmd02PrintVerification(validInput).verified, true);
  assert.equal(evaluateAmd02PrintVerification(validInput).badgeLabelUr, 'موافق للمطبوع');

  for (const broken of [
    { ...validInput, manifestSignatureVerified: false },
    { ...validInput, catalogIsPrintVerified: false },
    { ...validInput, bookMetaIsPrintVerified: false },
    { ...validInput, bookMetaBookId: 'other-book' },
    { ...validInput, editionLabel: null },
    { ...validInput, publisherId: '' },
    { ...validInput, sourceHash: '   ' },
  ]) {
    const res = evaluateAmd02PrintVerification(broken);
    assert.equal(res.verified, false);
    assert.equal(res.badgeLabelUr, 'ترقيم رقمي');
  }

  const store = new MonotonicManifestVersionStore(3);
  store.recordVerifiedVersion(2);
  assert.equal(store.getHighestVerifiedVersion(), 3);
  store.recordVerifiedVersion(9);
  assert.equal(store.getHighestVerifiedVersion(), 9);
});
