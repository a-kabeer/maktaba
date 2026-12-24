import { z } from 'zod';
import {
  MonotonicManifestVersionStore,
  parseTrustBundleFromEnv,
  verifySignedCatalogManifest,
  type ManifestVerificationResult,
} from './amd02';

export const WEB_API_BASE_URL =
  process.env.NEXT_PUBLIC_API_BASE_URL ?? 'http://localhost:8082';

export const WEB_MANIFEST_TRUST_BUNDLE = parseTrustBundleFromEnv(
  process.env.NEXT_PUBLIC_MANIFEST_TRUST_BUNDLE,
);

const webManifestVersionStore = new MonotonicManifestVersionStore(
  0,
  'mk_web_highest_verified_manifest_version',
);

export const HealthSchema = z.object({
  status: z.enum(['ok', 'degraded']),
  database: z.enum(['connected', 'unreachable']),
  error: z.string().optional(),
  time_utc: z.string(),
});

export type HealthStatus = z.infer<typeof HealthSchema>;

export const WebDbArtifactSchema = z.object({
  url: z.string(),
  sha256_zst: z.string(),
  sha256_raw: z.string(),
  compressed_bytes: z.number(),
  uncompressed_bytes: z.number(),
});

export const WebPdfArtifactSchema = z.object({
  url: z.string(),
  sha256_raw: z.string(),
  size_bytes: z.number(),
  page_count: z.number(),
});

export const WebCatalogSchema = z.object({
  manifest_version: z.number(),
  catalog_db: WebDbArtifactSchema,
  books: z.array(
    z.object({
      book_id: z.string(),
      edition_id: z.string(),
      version: z.number(),
      book_format: z.string(),
      is_print_verified: z.boolean(),
      db_artifact: WebDbArtifactSchema.nullable(),
      pdf_artifact: WebPdfArtifactSchema.nullable(),
    }),
  ),
});

export type WebCatalog = z.infer<typeof WebCatalogSchema>;

export const WebSignatureEnvelopeSchema = z.object({
  key_id: z.string(),
  algorithm: z.literal('Ed25519'),
  manifest_version: z.number(),
  published_at_unix: z.number(),
  expires_at_unix: z.number(),
  payload_sha256: z.string().regex(/^[0-9a-f]{64}$/),
  signature_b64: z.string(),
});

export const WebSignedCatalogManifestSchema = z.object({
  manifest: WebCatalogSchema,
  signature: WebSignatureEnvelopeSchema,
});

export type WebSignedCatalogManifest = z.infer<typeof WebSignedCatalogManifestSchema>;

export interface VerifiedWebCatalogResult {
  manifest: WebCatalog;
  manifestSignatureVerified: boolean;
  verification: ManifestVerificationResult | null;
}

export const WebBookDetailSchema = z.object({
  book_id: z.string(),
  edition_id: z.string(),
  version: z.number(),
  title: z.string(),
  language: z.enum(['ar', 'ur', 'en']),
  rtl_script: z.string(),
  book_format: z.enum(['unicode', 'pdf_only', 'hybrid_pdf_unicode', 'pdf_with_toc_index']),
  is_print_verified: z.boolean(),
  edition_label: z.string().nullable(),
  publisher_id: z.string().nullable(),
  publisher_name: z.string().nullable(),
  source_hash: z.string().nullable(),
  rights_status: z.enum(['public_domain', 'authorized_partner', 'open_license', 'restricted_hidden']),
  volume_count: z.number(),
  page_count: z.number().nullable(),
  pdf_object_key: z.string().nullable(),
  toc_nodes: z.array(
    z.object({
      node_id: z.string(),
      parent_id: z.string().nullable(),
      title: z.string(),
      start_passage_id: z.string().nullable(),
      pdf_page_no: z.number().nullable(),
      sort_order: z.number(),
    }),
  ),
});

export type WebBookDetail = z.infer<typeof WebBookDetailSchema>;

export async function getSignedCatalogManifest(): Promise<WebSignedCatalogManifest> {
  const res = await fetch(`${WEB_API_BASE_URL}/api/v1/catalog/manifest`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) throw new Error(`Signed manifest API returned HTTP ${res.status}`);
  return WebSignedCatalogManifestSchema.parse(await res.json());
}

/**
 * Fetches `/api/v1/catalog/manifest` and verifies RFC 8785 JCS + Ed25519 against
 * the configured trust bundle and monotonic version store. Falls back to
 * `/api/v1/catalog` with `manifestSignatureVerified: false` (strictly fail-closed)
 * if the signed endpoint is unavailable.
 */
export async function getVerifiedCatalogManifest(): Promise<VerifiedWebCatalogResult> {
  try {
    const signed = await getSignedCatalogManifest();
    const highest = webManifestVersionStore.getHighestVerifiedVersion();
    const verification = await verifySignedCatalogManifest(
      signed,
      WEB_MANIFEST_TRUST_BUNDLE,
      { highestVerifiedVersion: highest },
    );
    if (verification.verified) {
      webManifestVersionStore.recordVerifiedVersion(verification.manifestVersion);
      return {
        manifest: signed.manifest,
        manifestSignatureVerified: true,
        verification,
      };
    }
    return {
      manifest: signed.manifest,
      manifestSignatureVerified: false,
      verification,
    };
  } catch {
    const manifest = await getCatalog();
    return {
      manifest,
      manifestSignatureVerified: false,
      verification: null,
    };
  }
}

export async function getBookDetail(bookId: string, editionId: string): Promise<WebBookDetail> {
  const url = `${WEB_API_BASE_URL}/api/v1/books/${encodeURIComponent(bookId)}/${encodeURIComponent(editionId)}`;
  const res = await fetch(url, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) {
    throw new Error(`Book API returned HTTP ${res.status}`);
  }
  return WebBookDetailSchema.parse(await res.json());
}

export async function getApiHealth(): Promise<HealthStatus> {
  const res = await fetch(`${WEB_API_BASE_URL}/health`, {
    headers: { Accept: 'application/json' },
  });
  const data = await res.json();
  return HealthSchema.parse(data);
}

export async function getCatalog(): Promise<WebCatalog> {
  const res = await fetch(`${WEB_API_BASE_URL}/api/v1/catalog`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) {
    throw new Error(`Catalog API returned HTTP ${res.status}`);
  }
  const data = await res.json();
  return WebCatalogSchema.parse(data);
}
