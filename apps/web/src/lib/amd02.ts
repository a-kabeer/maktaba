export interface SignatureEnvelopeLike {
  key_id: string;
  algorithm: string;
  manifest_version: number;
  published_at_unix: number;
  expires_at_unix: number;
  payload_sha256: string;
  signature_b64: string;
}

export interface SignedManifestEnvelope<TManifest extends { manifest_version: number }> {
  manifest: TManifest;
  signature: SignatureEnvelopeLike;
}

export interface ManifestTrustBundle {
  trustedKeys: Record<string, string>;
  revokedKeyIds: string[];
}

export type ManifestVerificationFailure =
  | 'unsupported_algorithm'
  | 'version_mismatch'
  | 'invalid_timestamps'
  | 'expired'
  | 'rollback_rejected'
  | 'revoked_key'
  | 'unknown_key'
  | 'invalid_key_material'
  | 'payload_digest_mismatch'
  | 'invalid_signature'
  | 'crypto_unavailable';

export type ManifestVerificationResult =
  | {
      verified: true;
      keyId: string;
      manifestVersion: number;
      payloadSha256: string;
    }
  | {
      verified: false;
      failure: ManifestVerificationFailure;
      detail: string;
    };

export interface VerifyManifestOptions {
  nowUnix?: number;
  highestVerifiedVersion?: number;
  subtle?: SubtleCrypto;
}

export interface BookPrintAttestationInput {
  manifestSignatureVerified: boolean;
  catalogIsPrintVerified: boolean;
  bookMetaIsPrintVerified: boolean;
  catalogBookId?: string;
  catalogEditionId?: string;
  bookMetaBookId?: string | null;
  bookMetaEditionId?: string | null;
  editionLabel?: string | null;
  publisherId?: string | null;
  sourceHash?: string | null;
}

export interface Amd02PrintVerificationResult {
  verified: boolean;
  badgeLabelUr: 'موافق للمطبوع' | 'ترقيم رقمي';
  missingConditions: string[];
}

const ED25519_SPKI_PREFIX = new Uint8Array([
  0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
]);

export const EMPTY_TRUST_BUNDLE: ManifestTrustBundle = {
  trustedKeys: {},
  revokedKeyIds: [],
};

/**
 * Safely parses a JSON trust bundle from an environment variable.
 * Fails closed to an empty trust bundle whenever unset or malformed.
 */
export function parseTrustBundleFromEnv(rawJson: string | undefined | null): ManifestTrustBundle {
  if (!rawJson || !rawJson.trim()) {
    return { trustedKeys: {}, revokedKeyIds: [] };
  }
  try {
    const parsed = JSON.parse(rawJson) as unknown;
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return { trustedKeys: {}, revokedKeyIds: [] };
    }
    const obj = parsed as Record<string, unknown>;
    const rawTrusted = obj.trustedKeys ?? obj.trusted_keys;
    const rawRevoked = obj.revokedKeyIds ?? obj.revoked_key_ids;

    const trustedKeys: Record<string, string> = {};
    if (rawTrusted && typeof rawTrusted === 'object' && !Array.isArray(rawTrusted)) {
      for (const [k, v] of Object.entries(rawTrusted as Record<string, unknown>)) {
        if (typeof k === 'string' && k.trim() && typeof v === 'string' && v.trim()) {
          trustedKeys[k.trim()] = v.trim();
        }
      }
    }

    const revokedKeyIds: string[] = [];
    if (Array.isArray(rawRevoked)) {
      for (const entry of rawRevoked) {
        if (typeof entry === 'string' && entry.trim()) {
          revokedKeyIds.push(entry.trim());
        }
      }
    }

    return { trustedKeys, revokedKeyIds };
  } catch {
    return { trustedKeys: {}, revokedKeyIds: [] };
  }
}

/**
 * Canonicalizes any JSON value strictly per RFC 8785 (JSON Canonicalization Scheme).
 * Object properties are sorted by UTF-16 code units, matching Rust/Go signers.
 */
export function canonicalizeJcs(value: unknown): string {
  if (value === null) {
    return 'null';
  }
  const kind = typeof value;
  if (kind === 'boolean') {
    return value ? 'true' : 'false';
  }
  if (kind === 'number') {
    const num = value as number;
    if (!Number.isFinite(num)) {
      throw new Error('RFC 8785 JCS forbids NaN and Infinity');
    }
    if (Object.is(num, -0)) {
      return '0';
    }
    return JSON.stringify(num);
  }
  if (kind === 'string') {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    const items = value.map((item) => (item === undefined ? 'null' : canonicalizeJcs(item)));
    return `[${items.join(',')}]`;
  }
  if (kind === 'object') {
    const record = value as Record<string, unknown>;
    const keys = Object.keys(record).sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
    const pairs: string[] = [];
    for (const key of keys) {
      const prop = record[key];
      if (prop === undefined) {
        continue;
      }
      pairs.push(`${JSON.stringify(key)}:${canonicalizeJcs(prop)}`);
    }
    return `{${pairs.join(',')}}`;
  }
  throw new Error(`Unsupported value type for RFC 8785 JCS: ${kind}`);
}

function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer;
}

function bytesToHex(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 1) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

function decodeHex(hex: string): Uint8Array | null {
  const cleaned = hex.trim();
  if (cleaned.length === 0 || cleaned.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(cleaned)) {
    return null;
  }
  const bytes = new Uint8Array(cleaned.length / 2);
  for (let i = 0; i < bytes.length; i += 1) {
    bytes[i] = Number.parseInt(cleaned.slice(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

function decodeBase64(b64: string): Uint8Array | null {
  const cleaned = b64.replace(/\s+/g, '');
  if (!cleaned || cleaned.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(cleaned)) {
    return null;
  }
  try {
    const binary = globalThis.atob(cleaned);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) {
      bytes[i] = binary.charCodeAt(i);
    }
    return bytes;
  } catch {
    return null;
  }
}

function startsWithPrefix(bytes: Uint8Array, prefix: Uint8Array): boolean {
  if (bytes.length < prefix.length) {
    return false;
  }
  for (let i = 0; i < prefix.length; i += 1) {
    if (bytes[i] !== prefix[i]) {
      return false;
    }
  }
  return true;
}

function decodeEd25519PublicKey(encoded: string): Uint8Array | null {
  const trimmed = encoded.trim();
  if (/^[0-9a-fA-F]{64}$/.test(trimmed)) {
    return decodeHex(trimmed);
  }
  const decoded = decodeBase64(trimmed);
  if (!decoded) {
    return null;
  }
  if (decoded.length === 32) {
    return decoded;
  }
  if (decoded.length === 44 && startsWithPrefix(decoded, ED25519_SPKI_PREFIX)) {
    return decoded.slice(ED25519_SPKI_PREFIX.length);
  }
  return null;
}

function wrapEd25519Spki(rawPublicKey32: Uint8Array): ArrayBuffer {
  const spki = new Uint8Array(ED25519_SPKI_PREFIX.length + rawPublicKey32.length);
  spki.set(ED25519_SPKI_PREFIX, 0);
  spki.set(rawPublicKey32, ED25519_SPKI_PREFIX.length);
  return spki.buffer;
}

/**
 * Verifies a signed catalog manifest against RFC 8785 JCS, SHA-256 digest,
 * Ed25519 trust bundle, revocation list, expiry window, and monotonic anti-rollback.
 * Strictly fails closed on any verification error or missing crypto support.
 */
export async function verifySignedCatalogManifest<TManifest extends { manifest_version: number }>(
  signed: SignedManifestEnvelope<TManifest>,
  trustBundle: ManifestTrustBundle,
  options: VerifyManifestOptions = {},
): Promise<ManifestVerificationResult> {
  const { manifest, signature } = signed;
  const nowUnix = options.nowUnix ?? Math.floor(Date.now() / 1000);
  const highestVerifiedVersion = options.highestVerifiedVersion ?? 0;

  if (signature.algorithm !== 'Ed25519') {
    return {
      verified: false,
      failure: 'unsupported_algorithm',
      detail: 'Manifest signature algorithm must be Ed25519.',
    };
  }

  if (signature.manifest_version !== manifest.manifest_version) {
    return {
      verified: false,
      failure: 'version_mismatch',
      detail: 'Signature envelope manifest_version does not match payload.',
    };
  }

  if (
    !Number.isFinite(signature.published_at_unix) ||
    !Number.isFinite(signature.expires_at_unix) ||
    signature.published_at_unix > signature.expires_at_unix
  ) {
    return {
      verified: false,
      failure: 'invalid_timestamps',
      detail: 'Manifest signature timestamps are invalid.',
    };
  }

  if (nowUnix >= signature.expires_at_unix) {
    return {
      verified: false,
      failure: 'expired',
      detail: 'Signed catalog manifest has expired.',
    };
  }

  if (signature.manifest_version <= highestVerifiedVersion) {
    return {
      verified: false,
      failure: 'rollback_rejected',
      detail: 'Manifest version does not advance highest verified version.',
    };
  }

  const revoked = new Set(trustBundle.revokedKeyIds);
  if (revoked.has(signature.key_id)) {
    return {
      verified: false,
      failure: 'revoked_key',
      detail: 'Manifest signing key has been revoked.',
    };
  }

  const encodedPublicKey = trustBundle.trustedKeys[signature.key_id];
  if (!encodedPublicKey) {
    return {
      verified: false,
      failure: 'unknown_key',
      detail: 'Manifest signing key is not in the trusted key bundle.',
    };
  }

  const rawPublicKey = decodeEd25519PublicKey(encodedPublicKey);
  if (!rawPublicKey) {
    return {
      verified: false,
      failure: 'invalid_key_material',
      detail: 'Trusted Ed25519 public key encoding is invalid.',
    };
  }

  const signatureBytes = decodeBase64(signature.signature_b64);
  if (!signatureBytes || signatureBytes.length !== 64) {
    return {
      verified: false,
      failure: 'invalid_signature',
      detail: 'Ed25519 signature must decode to 64 bytes.',
    };
  }

  const subtle = options.subtle ?? globalThis.crypto?.subtle;
  if (!subtle) {
    return {
      verified: false,
      failure: 'crypto_unavailable',
      detail: 'Web Crypto API is unavailable in this runtime.',
    };
  }

  try {
    const canonicalJson = canonicalizeJcs(manifest);
    const encoder = new TextEncoder();
    const canonicalBytes = encoder.encode(canonicalJson);
    const digestBuffer = await subtle.digest('SHA-256', toArrayBuffer(canonicalBytes));
    const actualDigest = bytesToHex(new Uint8Array(digestBuffer));

    if (actualDigest !== signature.payload_sha256) {
      return {
        verified: false,
        failure: 'payload_digest_mismatch',
        detail: 'Canonical payload SHA-256 does not match signature envelope.',
      };
    }

    const cryptoKey = await subtle.importKey(
      'spki',
      wrapEd25519Spki(rawPublicKey),
      { name: 'Ed25519' },
      false,
      ['verify'],
    );
    const digestUtf8 = encoder.encode(actualDigest);
    const signatureValid = await subtle.verify(
      'Ed25519',
      cryptoKey,
      toArrayBuffer(signatureBytes),
      toArrayBuffer(digestUtf8),
    );
    if (!signatureValid) {
      return {
        verified: false,
        failure: 'invalid_signature',
        detail: 'Ed25519 signature verification failed.',
      };
    }

    return {
      verified: true,
      keyId: signature.key_id,
      manifestVersion: signature.manifest_version,
      payloadSha256: actualDigest,
    };
  } catch {
    return {
      verified: false,
      failure: 'crypto_unavailable',
      detail: 'Cryptographic manifest verification failed closed.',
    };
  }
}

function hasNonEmptyValue(value: string | null | undefined): boolean {
  return typeof value === 'string' && value.trim().length > 0;
}

/**
 * Enforces all 6 fail-closed AMD-02 provenance conditions before displaying
 * the scholarly print-verified badge (`موافق للمطبوع`).
 */
export function evaluateAmd02PrintVerification(
  input: BookPrintAttestationInput,
): Amd02PrintVerificationResult {
  const missingConditions: string[] = [];

  if (!input.manifestSignatureVerified) {
    missingConditions.push('manifest_signature');
  }
  if (!input.catalogIsPrintVerified) {
    missingConditions.push('catalog_print_verified');
  }
  if (!input.bookMetaIsPrintVerified) {
    missingConditions.push('book_meta_print_verified');
  }
  if (
    (input.catalogBookId &&
      input.bookMetaBookId !== undefined &&
      input.bookMetaBookId !== input.catalogBookId) ||
    (input.catalogEditionId &&
      input.bookMetaEditionId !== undefined &&
      input.bookMetaEditionId !== input.catalogEditionId)
  ) {
    missingConditions.push('book_edition_match');
  }
  if (!hasNonEmptyValue(input.editionLabel)) {
    missingConditions.push('edition_label');
  }
  if (!hasNonEmptyValue(input.publisherId)) {
    missingConditions.push('publisher_id');
  }
  if (!hasNonEmptyValue(input.sourceHash)) {
    missingConditions.push('source_hash');
  }

  const verified = missingConditions.length === 0;
  return {
    verified,
    badgeLabelUr: verified ? 'موافق للمطبوع' : 'ترقيم رقمي',
    missingConditions,
  };
}

export class MonotonicManifestVersionStore {
  private highestVerifiedVersion: number;
  private readonly storageKey?: string;

  constructor(initialVersion = 0, storageKey?: string) {
    this.highestVerifiedVersion = initialVersion;
    this.storageKey = storageKey;
    if (storageKey) {
      const persisted = this.readPersisted(storageKey);
      if (persisted > this.highestVerifiedVersion) {
        this.highestVerifiedVersion = persisted;
      }
    }
  }

  getHighestVerifiedVersion(): number {
    return this.highestVerifiedVersion;
  }

  recordVerifiedVersion(version: number): void {
    if (version > this.highestVerifiedVersion) {
      this.highestVerifiedVersion = version;
      if (this.storageKey) {
        this.writePersisted(this.storageKey, version);
      }
    }
  }

  private readPersisted(key: string): number {
    try {
      const raw = globalThis.localStorage?.getItem(key);
      if (!raw) return 0;
      const parsed = Number.parseInt(raw, 10);
      return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
    } catch {
      return 0;
    }
  }

  private writePersisted(key: string, version: number): void {
    try {
      globalThis.localStorage?.setItem(key, String(version));
    } catch {
      // Ignore storage errors in restricted contexts.
    }
  }
}
