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
    manifest_version: 5,
    catalog_db: {
      url: 'https://example.org/catalog.db.zst',
      sha256_zst: 'a'.repeat(64),
      sha256_raw: 'b'.repeat(64),
      compressed_bytes: 100,
      uncompressed_bytes: 200,
    },
    books: [
      {
        book_id: 'sample-ur-002',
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
    key_id: 'pub-2026-01',
    algorithm: 'Ed25519',
    manifest_version: 5,
    published_at_unix: 1000,
    expires_at_unix: 2000,
    payload_sha256: digestHex,
    signature_b64: sigBytes.toString('base64'),
    ...overrides,
  };

  const trustBundle = {
    trustedKeys: {
      'pub-2026-01': rawPubKey.toString('base64'),
    },
    revokedKeyIds: [],
  };

  return { manifest, signature, trustBundle };
}

test('D-04 RFC 8785 JCS canonicalization is key-order invariant', () => {
  const a = canonicalizeJcs({ z: 1, a: { d: true, b: -0, c: [1, undefined, 'اردو'] } });
  const b = canonicalizeJcs({ a: { c: [1, null, 'اردو'], b: 0, d: true }, z: 1 });
  assert.equal(a, b);
  assert.equal(a, '{"a":{"b":0,"c":[1,null,"اردو"],"d":true},"z":1}');
});

test('D-04 verifies valid Ed25519 signed catalog manifest with key-order invariance', async () => {
  const { manifest, signature, trustBundle } = generateSignedFixture();
  const reorderedManifest = {
    books: manifest.books,
    catalog_db: manifest.catalog_db,
    manifest_version: manifest.manifest_version,
  };

  const result = await verifySignedCatalogManifest(
    { manifest: reorderedManifest, signature },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 4 },
  );

  assert.equal(result.verified, true);
  if (result.verified) {
    assert.equal(result.keyId, 'pub-2026-01');
    assert.equal(result.manifestVersion, 5);
  }
});

test('D-04 fails closed on expiry, rollback, revoked key, unknown key, tamper, and bad signature', async () => {
  const { manifest, signature, trustBundle } = generateSignedFixture();

  const expiredExact = await verifySignedCatalogManifest(
    { manifest, signature },
    trustBundle,
    { nowUnix: 2000, highestVerifiedVersion: 4 },
  );
  assert.equal(expiredExact.verified, false);
  assert.equal(expiredExact.failure, 'expired');

  const rollbackEqual = await verifySignedCatalogManifest(
    { manifest, signature },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 5 },
  );
  assert.equal(rollbackEqual.verified, false);
  assert.equal(rollbackEqual.failure, 'rollback_rejected');

  const revoked = await verifySignedCatalogManifest(
    { manifest, signature },
    { ...trustBundle, revokedKeyIds: ['pub-2026-01'] },
    { nowUnix: 1500, highestVerifiedVersion: 4 },
  );
  assert.equal(revoked.verified, false);
  assert.equal(revoked.failure, 'revoked_key');

  const unknownKey = await verifySignedCatalogManifest(
    { manifest, signature },
    parseTrustBundleFromEnv(''),
    { nowUnix: 1500, highestVerifiedVersion: 4 },
  );
  assert.equal(unknownKey.verified, false);
  assert.equal(unknownKey.failure, 'unknown_key');

  const tampered = await verifySignedCatalogManifest(
    {
      manifest: {
        ...manifest,
        books: [{ ...manifest.books[0], is_print_verified: false }],
      },
      signature,
    },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 4 },
  );
  assert.equal(tampered.verified, false);
  assert.equal(tampered.failure, 'payload_digest_mismatch');

  const badSig = await verifySignedCatalogManifest(
    {
      manifest,
      signature: { ...signature, signature_b64: Buffer.alloc(64, 1).toString('base64') },
    },
    trustBundle,
    { nowUnix: 1500, highestVerifiedVersion: 4 },
  );
  assert.equal(badSig.verified, false);
  assert.equal(badSig.failure, 'invalid_signature');
});

test('D-04 enforces all 6 fail-closed AMD-02 print verification conditions', () => {
  const validInput = {
    manifestSignatureVerified: true,
    catalogIsPrintVerified: true,
    bookMetaIsPrintVerified: true,
    catalogBookId: 'sample-ur-002',
    catalogEditionId: 'ed-1',
    bookMetaBookId: 'sample-ur-002',
    bookMetaEditionId: 'ed-1',
    editionLabel: 'طبع اول',
    publisherId: 'pub-kabeer',
    sourceHash: 'c'.repeat(64),
  };

  const ok = evaluateAmd02PrintVerification(validInput);
  assert.equal(ok.verified, true);
  assert.equal(ok.badgeLabelUr, 'موافق للمطبوع');
  assert.deepEqual(ok.missingConditions, []);

  const failingCases = [
    { ...validInput, manifestSignatureVerified: false },
    { ...validInput, catalogIsPrintVerified: false },
    { ...validInput, bookMetaIsPrintVerified: false },
    { ...validInput, bookMetaEditionId: 'ed-other' },
    { ...validInput, editionLabel: '   ' },
    { ...validInput, publisherId: null },
    { ...validInput, sourceHash: '' },
  ];

  for (const input of failingCases) {
    const res = evaluateAmd02PrintVerification(input);
    assert.equal(res.verified, false);
    assert.equal(res.badgeLabelUr, 'ترقيم رقمي');
    assert.ok(res.missingConditions.length > 0);
  }
});

test('D-04 MonotonicManifestVersionStore only advances forward', () => {
  const store = new MonotonicManifestVersionStore(2);
  store.recordVerifiedVersion(1);
  assert.equal(store.getHighestVerifiedVersion(), 2);
  store.recordVerifiedVersion(5);
  assert.equal(store.getHighestVerifiedVersion(), 5);
});
