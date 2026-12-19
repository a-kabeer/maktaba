import { z } from 'zod';

export const API_BASE_URL =
  import.meta.env.VITE_API_BASE_URL ?? 'http://localhost:8082';

export const HealthResponseSchema = z.object({
  status: z.enum(['ok', 'degraded']),
  database: z.enum(['connected', 'unreachable']),
  error: z.string().optional(),
  time_utc: z.string(),
});

export type HealthResponse = z.infer<typeof HealthResponseSchema>;

export const BookRowSchema = z.object({
  bookId: z.string(),
  title: z.string(),
  author: z.string(),
  language: z.enum(['ar', 'ur', 'en']),
  bookFormat: z.enum(['unicode', 'pdf_only', 'hybrid_pdf_unicode', 'pdf_with_toc_index']),
  isPrintVerified: z.boolean(),
  hasProvenance: z.boolean(),
});

export type BookRow = z.infer<typeof BookRowSchema>;

export const CatalogManifestBookSchema = z.object({
  book_id: z.string(),
  edition_id: z.string(),
  version: z.number(),
  book_format: z.enum(['unicode', 'pdf_only', 'hybrid_pdf_unicode', 'pdf_with_toc_index']),
  is_print_verified: z.boolean(),
  db_artifact: z
    .object({
      url: z.string(),
      sha256_zst: z.string(),
      sha256_raw: z.string(),
      compressed_bytes: z.number(),
      uncompressed_bytes: z.number(),
    })
    .nullable()
    .optional(),
  pdf_artifact: z.unknown().nullable().optional(),
});

export const CatalogManifestSchema = z.object({
  manifest_version: z.number(),
  books: z.array(CatalogManifestBookSchema),
});

export type CatalogManifest = z.infer<typeof CatalogManifestSchema>;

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
  book_meta: z.array(
    z.object({
      book_id: z.string(),
      title: z.string(),
      language: z.string(),
      is_print_verified: z.number(),
    }),
  ),
  passages: z.array(
    z.object({
      passage_id: z.string(),
      seq_no: z.number(),
      volume_no: z.number().nullable().optional(),
      printed_page_no: z.number().nullable().optional(),
      body_display: z.string(),
    }),
  ),
  footnotes: z.array(
    z.object({
      footnote_id: z.string(),
      passage_id: z.string(),
      marker_index: z.number(),
      body_display: z.string(),
    }),
  ),
});

export type BookPassagesResponse = z.infer<typeof BookPassagesResponseSchema>;

export async function fetchBookPassages(bookId: string): Promise<BookPassagesResponse> {
  const res = await fetch(`${API_BASE_URL}/api/v1/books/${encodeURIComponent(bookId)}/passages`, {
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
