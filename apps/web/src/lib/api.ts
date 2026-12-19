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

export const WebCatalogSchema = z.object({
  manifest_version: z.number(),
  books: z.array(
    z.object({
      book_id: z.string(),
      edition_id: z.string(),
      version: z.number(),
      book_format: z.string(),
      is_print_verified: z.boolean(),
      db_artifact: z
        .object({
          sha256_raw: z.string(),
        })
        .nullable()
        .optional(),
    }),
  ),
});

export type WebCatalog = z.infer<typeof WebCatalogSchema>;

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
