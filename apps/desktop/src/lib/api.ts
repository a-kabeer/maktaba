import { z } from 'zod';
import {
  MonotonicManifestVersionStore,
  parseTrustBundleFromEnv,
  verifySignedCatalogManifest,
  type ManifestVerificationResult,
} from './amd02';

export const API_BASE_URL =
  import.meta.env.VITE_API_BASE_URL ?? 'http://localhost:8082';

export const MANIFEST_TRUST_BUNDLE = parseTrustBundleFromEnv(
  import.meta.env.VITE_MANIFEST_TRUST_BUNDLE,
);

const manifestVersionStore = new MonotonicManifestVersionStore(
  0,
  'mk_desktop_highest_verified_manifest_version',
);

export const HealthResponseSchema = z.object({
  status: z.enum(['ok', 'degraded']),
  database: z.enum(['connected', 'unreachable']),
  error: z.string().optional(),
  time_utc: z.string(),
});

export type HealthResponse = z.infer<typeof HealthResponseSchema>;

export const BookRowSchema = z.object({
  bookId: z.string(),
  editionId: z.string(),
  title: z.string(),
  author: z.string(),
  language: z.enum(['ar', 'ur', 'en']),
  bookFormat: z.enum(['unicode', 'pdf_only', 'hybrid_pdf_unicode', 'pdf_with_toc_index']),
  isPrintVerified: z.boolean(),
  hasProvenance: z.boolean(),
});

export type BookRow = z.infer<typeof BookRowSchema>;

export const DbArtifactSchema = z.object({
  url: z.string(),
  sha256_zst: z.string(),
  sha256_raw: z.string(),
  compressed_bytes: z.number(),
  uncompressed_bytes: z.number(),
});

export const PdfArtifactSchema = z.object({
  url: z.string(),
  sha256_raw: z.string(),
  size_bytes: z.number(),
  page_count: z.number(),
});

export const CatalogManifestBookSchema = z.object({
  book_id: z.string(),
  edition_id: z.string(),
  version: z.number(),
  book_format: z.enum(['unicode', 'pdf_only', 'hybrid_pdf_unicode', 'pdf_with_toc_index']),
  is_print_verified: z.boolean(),
  db_artifact: DbArtifactSchema.nullable(),
  pdf_artifact: PdfArtifactSchema.nullable(),
});

export const CatalogManifestSchema = z.object({
  manifest_version: z.number(),
  catalog_db: DbArtifactSchema,
  books: z.array(CatalogManifestBookSchema),
});

export type CatalogManifest = z.infer<typeof CatalogManifestSchema>;

export const SignatureEnvelopeSchema = z.object({
  key_id: z.string(),
  algorithm: z.literal('Ed25519'),
  manifest_version: z.number(),
  published_at_unix: z.number(),
  expires_at_unix: z.number(),
  payload_sha256: z.string().regex(/^[0-9a-f]{64}$/),
  signature_b64: z.string(),
});

export const SignedCatalogManifestSchema = z.object({
  manifest: CatalogManifestSchema,
  signature: SignatureEnvelopeSchema,
});

export type SignedCatalogManifest = z.infer<typeof SignedCatalogManifestSchema>;

export interface VerifiedCatalogResult {
  manifest: CatalogManifest;
  manifestSignatureVerified: boolean;
  verification: ManifestVerificationResult | null;
}

export async function fetchSignedCatalogManifest(): Promise<SignedCatalogManifest> {
  const res = await fetch(`${API_BASE_URL}/api/v1/catalog/manifest`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) throw new Error(`Signed manifest API returned HTTP ${res.status}`);
  return SignedCatalogManifestSchema.parse(await res.json());
}

/**
 * Fetches `/api/v1/catalog/manifest` and verifies RFC 8785 JCS + Ed25519 against
 * the configured trust bundle and monotonic version store. Falls back to
 * `/api/v1/catalog` with `manifestSignatureVerified: false` (strictly fail-closed)
 * if the signed endpoint is unavailable.
 */
export async function fetchVerifiedCatalogManifest(): Promise<VerifiedCatalogResult> {
  try {
    const signed = await fetchSignedCatalogManifest();
    const highest = manifestVersionStore.getHighestVerifiedVersion();
    const verification = await verifySignedCatalogManifest(
      signed,
      MANIFEST_TRUST_BUNDLE,
      { highestVerifiedVersion: highest },
    );
    if (verification.verified) {
      manifestVersionStore.recordVerifiedVersion(verification.manifestVersion);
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
    const manifest = await fetchCatalog();
    return {
      manifest,
      manifestSignatureVerified: false,
      verification: null,
    };
  }
}

export const BookDetailResponseSchema = z.object({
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

export type BookDetailResponse = z.infer<typeof BookDetailResponseSchema>;

export async function fetchBookDetail(bookId: string, editionId: string): Promise<BookDetailResponse> {
  const url = `${API_BASE_URL}/api/v1/books/${encodeURIComponent(bookId)}/${encodeURIComponent(editionId)}`;
  const res = await fetch(url, { headers: { Accept: 'application/json' } });
  if (!res.ok) throw new Error(`Book API returned HTTP ${res.status}`);
  return BookDetailResponseSchema.parse(await res.json());
}

export async function fetchApiHealth(): Promise<HealthResponse> {
  const res = await fetch(`${API_BASE_URL}/health`, {
    headers: { Accept: 'application/json' },
  });
  const json = await res.json();
  return HealthResponseSchema.parse(json);
}

export async function fetchCatalog(): Promise<CatalogManifest> {
  const res = await fetch(`${API_BASE_URL}/api/v1/catalog`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) {
    throw new Error(`Catalog API returned HTTP ${res.status}`);
  }
  const json = await res.json();
  return CatalogManifestSchema.parse(json);
}

export const BookPassagesResponseSchema = z.object({
  book_id: z.string(),
  edition_id: z.string(),
  is_print_verified: z.boolean(),
  passages: z.array(
    z.object({
      passage_id: z.string(),
      seq_no: z.number(),
      toc_node_id: z.string().nullable(),
      volume_no: z.number().nullable().optional(),
      printed_page_no: z.number().nullable().optional(),
      pdf_page_no: z.number().nullable(),
      body_display: z.string(),
      content_json: z.unknown(),
    }),
  ),
  footnotes: z.array(
    z.object({
      footnote_id: z.string(),
      passage_id: z.string(),
      marker_index: z.number(),
      body_display: z.string(),
      content_json: z.unknown(),
    }),
  ),
  page_mappings: z.array(
    z.object({
      pdf_edition_id: z.string(),
      passage_id: z.string().nullable(),
      volume_no: z.number().nullable(),
      printed_page_no: z.number().nullable(),
      pdf_page_no: z.number(),
    }),
  ),
});

export type BookPassagesResponse = z.infer<typeof BookPassagesResponseSchema>;

export async function fetchBookPassages(bookId: string, editionId: string): Promise<BookPassagesResponse> {
  const url = `${API_BASE_URL}/api/v1/books/${encodeURIComponent(bookId)}/${encodeURIComponent(editionId)}/passages`;
  const res = await fetch(url, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) {
    throw new Error(`Passages API returned HTTP ${res.status}`);
  }
  const json = await res.json();
  return BookPassagesResponseSchema.parse(json);
}

export function bookArtifactUrl(relativeKey: string): string {
  const safeKey = relativeKey.replace(/^\/+/, '');
  return `${API_BASE_URL}/books/${safeKey}`;
}

export const CatalogBookMetadataSchema = z.object({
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
  rights_status: z.string(),
  volume_count: z.number(),
  page_count: z.number().nullable(),
  excerpt: z.string(),
  db_artifact: DbArtifactSchema.nullable(),
  pdf_artifact: PdfArtifactSchema.nullable(),
});

export type CatalogBookMetadata = z.infer<typeof CatalogBookMetadataSchema>;

export const CatalogBooksResponseSchema = z.object({
  manifest_version: z.number(),
  books: z.array(CatalogBookMetadataSchema),
});

export type CatalogBooksResponse = z.infer<typeof CatalogBooksResponseSchema>;

export async function fetchCatalogBooks(): Promise<CatalogBooksResponse> {
  const res = await fetch(`${API_BASE_URL}/api/v1/catalog/books`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) {
    throw new Error(`Catalog books API returned HTTP ${res.status}`);
  }
  return CatalogBooksResponseSchema.parse(await res.json());
}
