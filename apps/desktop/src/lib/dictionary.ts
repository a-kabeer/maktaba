import type { BookRow } from './api';

export interface DictionaryHit {
  entry_id: string;
  book_id: string;
  passage_id: string;
  headword_display: string;
  root_ar: string | null;
  score: number;
}

export interface DictionaryLookupResponse {
  mode: 'exact' | 'broad';
  hits: DictionaryHit[];
}

/**
 * Enforces `MKB-40` / `F-125` visibility rule:
 * Word-tap / context-menu Lughat lookup is enabled ONLY in Unicode reading modes
 * (`unicode`, or `hybrid_pdf_unicode` when viewing Unicode text). Strictly hidden
 * in `pdf_only` and `pdf_with_toc_index`.
 */
export function isDictionaryLookupEnabled(
  bookFormat: BookRow['bookFormat'],
  activeMode: 'unicode' | 'pdf',
): boolean {
  if (bookFormat === 'unicode') return true;
  if (bookFormat === 'hybrid_pdf_unicode' && activeMode === 'unicode') return true;
  return false;
}

export function buildDictionaryLookupUrl(
  baseUrl: string,
  query: string,
  mode: 'exact' | 'broad' = 'exact',
  limit = 10,
): string {
  const safeBase = baseUrl.replace(/\/+$/, '');
  const safeLimit = Math.min(50, Math.max(1, Math.trunc(limit)));
  const params = new URLSearchParams({
    q: query.trim(),
    mode,
    limit: String(safeLimit),
  });
  return `${safeBase}/api/v1/dictionary?${params.toString()}`;
}

export async function lookupDictionaryTerm(
  baseUrl: string,
  query: string,
  mode: 'exact' | 'broad' = 'exact',
  limit = 10,
  fetchImpl: typeof fetch = fetch,
): Promise<DictionaryLookupResponse> {
  const trimmed = query.trim();
  if (!trimmed) {
    return { mode, hits: [] };
  }
  const url = buildDictionaryLookupUrl(baseUrl, trimmed, mode, limit);
  const res = await fetchImpl(url, { headers: { Accept: 'application/json' } });
  if (!res.ok) {
    throw new Error(`Dictionary lookup failed with HTTP ${res.status}`);
  }
  return (await res.json()) as DictionaryLookupResponse;
}
