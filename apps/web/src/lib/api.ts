import { z } from 'zod';

export const WEB_API_BASE_URL =
  process.env.NEXT_PUBLIC_API_BASE_URL ?? 'http://localhost:8082';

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

export async function getSignedCatalogManifest(): Promise<z.infer<typeof WebSignedCatalogManifestSchema>> {
  const res = await fetch(`${WEB_API_BASE_URL}/api/v1/catalog/manifest`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) throw new Error(`Signed manifest API returned HTTP ${res.status}`);
  return WebSignedCatalogManifestSchema.parse(await res.json());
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
