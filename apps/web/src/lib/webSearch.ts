import type { WebUiLang } from './webUiStrings';

export const WEB_SEARCH_DEFAULT_LIMIT = 20;
export const WEB_SEARCH_MIN_LIMIT = 1;
export const WEB_SEARCH_MAX_LIMIT = 100;
export const WEB_SEARCH_LIMIT_OPTIONS = [20, 50, 100] as const;

export type WebSearchMode = 'exact' | 'broad';

export interface WebSearchQuery {
  query: string;
  mode?: WebSearchMode;
  limit?: number;
  isPrintVerifiedOnly?: boolean;
}

export interface WebSearchHit {
  book_id: string;
  edition_id: string;
  passage_id: string;
  volume_no: number | null;
  printed_page_no: number | null;
  snippet: string;
  mark_offsets: [number, number][];
  is_print_verified: boolean;
}

export interface WebSearchResponse {
  mode: WebSearchMode;
  total_hits: number;
  hits: WebSearchHit[];
}

export interface WebSearchHighlightSegment {
  text: string;
  highlighted: boolean;
}

export type WebSearchErrorCode =
  | 'INDEX_UNAVAILABLE'
  | 'INVALID_REQUEST'
  | 'NETWORK_ERROR'
  | 'REQUEST_FAILED';

export class WebSearchError extends Error {
  readonly status: number;
  readonly code: WebSearchErrorCode;

  constructor(status: number, code: WebSearchErrorCode, message: string) {
    super(message);
    this.name = 'WebSearchError';
    this.status = status;
    this.code = code;
  }
}

export type WebSearchFetchLike = (
  input: string,
  init?: RequestInit,
) => Promise<Response>;

export interface ExecuteWebSearchOptions {
  baseUrl?: string;
  fetchImpl?: WebSearchFetchLike;
  signal?: AbortSignal;
}

export interface WebSearchUiStrings {
  readonly dir: 'rtl' | 'ltr';
  readonly uiFont: string;
  readonly pageTitle: string;
  readonly pageSubtitle: string;
  readonly backToLibrary: string;
  readonly searchInputPlaceholder: string;
  readonly searchButton: string;
  readonly clearButton: string;
  readonly modeLabel: string;
  readonly modeExactLabel: string;
  readonly modeExactHint: string;
  readonly modeBroadLabel: string;
  readonly modeBroadHint: string;
  readonly limitLabel: string;
  readonly verifiedOnlyLabel: string;
  readonly loadingLabel: string;
  readonly idleTitle: string;
  readonly idleBody: string;
  readonly examplesLabel: string;
  readonly emptyTitle: string;
  readonly emptyBody: string;
  readonly emptyVerifiedHint: string;
  readonly errorUnavailableTitle: string;
  readonly errorUnavailableBody: string;
  readonly errorGenericTitle: string;
  readonly errorGenericBody: string;
  readonly retryButton: string;
  readonly totalHitsPrefix: string;
  readonly showingLabel: string;
  readonly openReaderButton: string;
  readonly copyCitationButton: string;
  readonly copiedCitationButton: string;
  readonly badgeVerified: string;
  readonly badgeDigital: string;
  readonly volumePrefix: string;
  readonly pagePrefix: string;
}

const URDU_SPECIFIC_CHAR_REGEX = /[\u0679\u067E\u0686\u0688\u0691\u0698\u06A9\u06AF\u06BA\u06BE\u06C1\u06C2\u06C3\u06D2\u06D3]/;

function defaultSearchBaseUrl(): string {
  if (typeof process !== 'undefined' && process.env?.NEXT_PUBLIC_API_BASE_URL) {
    return process.env.NEXT_PUBLIC_API_BASE_URL;
  }
  return 'http://localhost:8082';
}

function asRecord(value: unknown): Record<string, unknown> {
  if (value && typeof value === 'object' && !Array.isArray(value)) {
    return value as Record<string, unknown>;
  }
  return {};
}

function asString(value: unknown, fallback = ''): string {
  return typeof value === 'string' ? value : fallback;
}

function asOptionalPositiveInt(value: unknown): number | null {
  if (typeof value === 'number' && Number.isInteger(value) && value >= 1) {
    return value;
  }
  return null;
}

export function parseWebSearchMode(raw?: string | null): WebSearchMode {
  if (typeof raw === 'string' && raw.trim().toLowerCase() === 'broad') {
    return 'broad';
  }
  return 'exact';
}

export function clampSearchLimit(
  raw?: number | string | null,
  fallback = WEB_SEARCH_DEFAULT_LIMIT,
): number {
  let parsed = fallback;
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    parsed = Math.trunc(raw);
  } else if (typeof raw === 'string' && /^\d+$/.test(raw.trim())) {
    parsed = Number.parseInt(raw.trim(), 10);
  }
  if (!Number.isFinite(parsed) || parsed < WEB_SEARCH_MIN_LIMIT) {
    return WEB_SEARCH_MIN_LIMIT;
  }
  if (parsed > WEB_SEARCH_MAX_LIMIT) {
    return WEB_SEARCH_MAX_LIMIT;
  }
  return parsed;
}

export function buildWebSearchApiUrl(
  baseUrl: string,
  input: WebSearchQuery,
): string {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const params = new URLSearchParams();
  params.set('q', input.query.trim());
  params.set('mode', parseWebSearchMode(input.mode));
  params.set('limit', String(clampSearchLimit(input.limit)));
  if (input.isPrintVerifiedOnly) {
    params.set('is_print_verified_only', 'true');
  }
  return `${cleanBase}/api/v1/search?${params.toString()}`;
}

export function buildWebSearchRouteUrl(input: WebSearchQuery): string {
  const params = new URLSearchParams();
  const trimmed = input.query.trim();
  if (trimmed) {
    params.set('q', trimmed);
  }
  const mode = parseWebSearchMode(input.mode);
  if (mode !== 'exact') {
    params.set('mode', mode);
  }
  const limit = clampSearchLimit(input.limit);
  if (limit !== WEB_SEARCH_DEFAULT_LIMIT) {
    params.set('limit', String(limit));
  }
  if (input.isPrintVerifiedOnly) {
    params.set('verified', '1');
  }
  const qs = params.toString();
  return qs ? `/search?${qs}` : '/search';
}

function firstParam(raw?: string | string[]): string | undefined {
  if (Array.isArray(raw)) {
    return raw[0];
  }
  return raw;
}

export function parseWebSearchRouteParams(params: {
  q?: string | string[];
  mode?: string | string[];
  limit?: string | string[];
  verified?: string | string[];
}): Required<WebSearchQuery> {
  const rawQuery = firstParam(params.q) ?? '';
  const rawMode = firstParam(params.mode);
  const rawLimit = firstParam(params.limit);
  const rawVerified = (firstParam(params.verified) ?? '').trim().toLowerCase();

  return {
    query: rawQuery.trim(),
    mode: parseWebSearchMode(rawMode),
    limit: rawLimit ? clampSearchLimit(rawLimit) : WEB_SEARCH_DEFAULT_LIMIT,
    isPrintVerifiedOnly: rawVerified === '1' || rawVerified === 'true',
  };
}

export function buildSearchHitDeepLink(
  hit: Pick<WebSearchHit, 'book_id' | 'edition_id' | 'volume_no' | 'printed_page_no'>,
): string {
  const safeVol = hit.volume_no != null && hit.volume_no >= 1 ? Math.trunc(hit.volume_no) : 1;
  const safePage =
    hit.printed_page_no != null && hit.printed_page_no >= 1
      ? Math.trunc(hit.printed_page_no)
      : 1;
  const base = `/b/${encodeURIComponent(hit.book_id)}/v/${safeVol}/p/${safePage}`;
  const trimmedEd = hit.edition_id?.trim();
  return trimmedEd ? `${base}?ed=${encodeURIComponent(trimmedEd)}` : base;
}

export function isLikelyUrduText(text: string): boolean {
  return URDU_SPECIFIC_CHAR_REGEX.test(text);
}

function normalizeIntervals(
  length: number,
  rawOffsets: readonly (readonly [number, number])[],
): [number, number][] {
  const valid: [number, number][] = [];
  for (const pair of rawOffsets) {
    if (!Array.isArray(pair) || pair.length < 2) continue;
    const start = Math.max(0, Math.min(length, Math.trunc(pair[0])));
    const end = Math.max(0, Math.min(length, Math.trunc(pair[1])));
    if (end > start) {
      valid.push([start, end]);
    }
  }
  if (valid.length === 0) return [];
  valid.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const merged: [number, number][] = [valid[0]];
  for (let i = 1; i < valid.length; i += 1) {
    const prev = merged[merged.length - 1];
    const curr = valid[i];
    if (curr[0] <= prev[1]) {
      prev[1] = Math.max(prev[1], curr[1]);
    } else {
      merged.push([curr[0], curr[1]]);
    }
  }
  return merged;
}

function findFallbackQueryIntervals(
  snippet: string,
  fallbackQuery?: string,
): [number, number][] {
  const trimmed = fallbackQuery?.trim() ?? '';
  if (!trimmed || !snippet) return [];
  const terms = Array.from(
    new Set(
      trimmed
        .split(/\s+/)
        .map((t) => t.trim())
        .filter((t) => t.length >= 2),
    ),
  );
  if (terms.length === 0) return [];

  const lowerSnippet = snippet.toLowerCase();
  const ranges: [number, number][] = [];
  for (const term of terms) {
    const needle = term.toLowerCase();
    let idx = 0;
    while (idx < lowerSnippet.length) {
      const found = lowerSnippet.indexOf(needle, idx);
      if (found === -1) break;
      ranges.push([found, found + needle.length]);
      idx = found + needle.length;
    }
  }
  return normalizeIntervals(snippet.length, ranges);
}

/**
 * Splits a search snippet into plain and highlighted segments using server
 * `mark_offsets` when provided, or safe substring matching of query terms when
 * offsets are empty.
 */
export function splitSnippetWithHighlights(
  snippet: string,
  markOffsets: readonly (readonly [number, number])[],
  fallbackQuery?: string,
): WebSearchHighlightSegment[] {
  if (!snippet) return [];
  const intervals =
    markOffsets.length > 0
      ? normalizeIntervals(snippet.length, markOffsets)
      : findFallbackQueryIntervals(snippet, fallbackQuery);

  if (intervals.length === 0) {
    return [{ text: snippet, highlighted: false }];
  }

  const segments: WebSearchHighlightSegment[] = [];
  let cursor = 0;
  for (const [start, end] of intervals) {
    if (start > cursor) {
      segments.push({ text: snippet.slice(cursor, start), highlighted: false });
    }
    segments.push({ text: snippet.slice(start, end), highlighted: true });
    cursor = end;
  }
  if (cursor < snippet.length) {
    segments.push({ text: snippet.slice(cursor), highlighted: false });
  }
  return segments;
}

function parseMarkOffsets(raw: unknown): [number, number][] {
  if (!Array.isArray(raw)) return [];
  const offsets: [number, number][] = [];
  for (const item of raw) {
    if (
      Array.isArray(item) &&
      item.length >= 2 &&
      typeof item[0] === 'number' &&
      typeof item[1] === 'number' &&
      Number.isFinite(item[0]) &&
      Number.isFinite(item[1])
    ) {
      offsets.push([Math.trunc(item[0]), Math.trunc(item[1])]);
    }
  }
  return offsets;
}

function parseSearchResponse(
  raw: unknown,
  fallbackMode: WebSearchMode,
): WebSearchResponse {
  const rec = asRecord(raw);
  const mode = parseWebSearchMode(asString(rec.mode, fallbackMode));
  const rawHits = Array.isArray(rec.hits) ? rec.hits : [];
  const hits: WebSearchHit[] = rawHits
    .map((entry) => {
      const row = asRecord(entry);
      const bookId = asString(row.book_id).trim();
      const passageId = asString(row.passage_id).trim();
      if (!bookId || !passageId) return null;
      return {
        book_id: bookId,
        edition_id: asString(row.edition_id).trim(),
        passage_id: passageId,
        volume_no: asOptionalPositiveInt(row.volume_no),
        printed_page_no: asOptionalPositiveInt(row.printed_page_no),
        snippet: asString(row.snippet),
        mark_offsets: parseMarkOffsets(row.mark_offsets),
        is_print_verified: row.is_print_verified === true,
      };
    })
    .filter((item): item is WebSearchHit => item !== null);

  const totalHits =
    typeof rec.total_hits === 'number' && Number.isFinite(rec.total_hits) && rec.total_hits >= 0
      ? Math.trunc(rec.total_hits)
      : hits.length;

  return {
    mode,
    total_hits: totalHits,
    hits,
  };
}

/**
 * Executes an online full-text search against `GET /api/v1/search`.
 * Short-circuits empty queries locally without making a network request.
 */
export async function executeWebSearch(
  input: WebSearchQuery,
  options: ExecuteWebSearchOptions = {},
): Promise<WebSearchResponse> {
  const mode = parseWebSearchMode(input.mode);
  const trimmed = input.query.trim();
  if (!trimmed) {
    return {
      mode,
      total_hits: 0,
      hits: [],
    };
  }

  const baseUrl = options.baseUrl ?? defaultSearchBaseUrl();
  const fetchImpl = options.fetchImpl ?? ((url, init) => fetch(url, init));
  const url = buildWebSearchApiUrl(baseUrl, {
    query: trimmed,
    mode,
    limit: input.limit,
    isPrintVerifiedOnly: input.isPrintVerifiedOnly,
  });

  let res: Response;
  try {
    res = await fetchImpl(url, {
      method: 'GET',
      headers: { Accept: 'application/json' },
      signal: options.signal,
    });
  } catch {
    throw new WebSearchError(0, 'NETWORK_ERROR', 'Search service could not be reached.');
  }

  if (!res.ok) {
    if (res.status === 503) {
      throw new WebSearchError(503, 'INDEX_UNAVAILABLE', 'Search index is currently unavailable.');
    }
    if (res.status === 400) {
      throw new WebSearchError(400, 'INVALID_REQUEST', 'Search query parameters were rejected.');
    }
    throw new WebSearchError(res.status, 'REQUEST_FAILED', 'Search request failed.');
  }

  const payload = (await res.json()) as unknown;
  return parseSearchResponse(payload, mode);
}

const SEARCH_STRINGS: Record<WebUiLang, WebSearchUiStrings> = {
  ur: {
    dir: 'rtl',
    uiFont: 'var(--mk-font-arabic-ui)',
    pageTitle: 'آن لائن تلاش',
    pageSubtitle: 'مکتبۃ الکبیر کی تمام دستیاب کتب میں عبارت، لفظ یا موضوع تلاش کریں۔',
    backToLibrary: 'کتب خانہ',
    searchInputPlaceholder: 'عبارت، لفظ یا موضوع درج کریں…',
    searchButton: 'تلاش کریں',
    clearButton: 'صاف کریں',
    modeLabel: 'اندازِ تلاش',
    modeExactLabel: 'عین مطابق',
    modeExactHint: 'اصل حروف اور اردو املا محفوظ رہتا ہے۔',
    modeBroadLabel: 'وسیع تلاش',
    modeBroadHint: 'اعراب اور معمولی املائی فرق نظرانداز کر کے تلاش کرتا ہے۔',
    limitLabel: 'زیادہ سے زیادہ نتائج',
    verifiedOnlyLabel: 'صرف موافق للمطبوع کتب',
    loadingLabel: 'تلاش جاری ہے…',
    idleTitle: 'کتب میں عبارت تلاش کریں',
    idleBody: 'کوئی اردو، عربی یا انگریزی لفظ یا جملہ لکھ کر تلاش شروع کریں۔',
    examplesLabel: 'نمونہ تلاش:',
    emptyTitle: 'کوئی نتیجہ نہیں ملا',
    emptyBody: 'اس عبارت سے مطابقت رکھنے والا کوئی حوالہ نہیں ملا۔ الفاظ بدل کر یا وسیع تلاش آزمائیں۔',
    emptyVerifiedHint: 'اگر آپ نے صرف موافق للمطبوع فلٹر لگایا ہے تو اسے ہٹا کر تمام کتب میں تلاش کریں۔',
    errorUnavailableTitle: 'تلاش کی سہولت اس وقت دستیاب نہیں',
    errorUnavailableBody: 'براہِ کرم کچھ دیر بعد دوبارہ کوشش کریں یا کتب خانے سے براہِ راست کتاب کھولیں۔',
    errorGenericTitle: 'تلاش مکمل نہ ہو سکی',
    errorGenericBody: 'رابطے میں دشواری پیش آئی۔ براہِ کرم دوبارہ کوشش کریں۔',
    retryButton: 'دوبارہ کوشش کریں',
    totalHitsPrefix: 'کل نتائج:',
    showingLabel: 'دکھائے جا رہے ہیں:',
    openReaderButton: 'مطالعہ کھولیں',
    copyCitationButton: 'حوالہ کاپی کریں',
    copiedCitationButton: 'حوالہ کاپی ہو گیا',
    badgeVerified: 'موافق للمطبوع',
    badgeDigital: 'ترقيم رقمي',
    volumePrefix: 'جلد',
    pagePrefix: 'صفحہ',
  },
  ar: {
    dir: 'rtl',
    uiFont: 'var(--mk-font-arabic-ui)',
    pageTitle: 'البحث المباشر',
    pageSubtitle: 'ابحث في نصوص الكتب المتاحة داخل مكتبة الكبير.',
    backToLibrary: 'المكتبة',
    searchInputPlaceholder: 'أدخل عبارة أو كلمة للبحث…',
    searchButton: 'بحث',
    clearButton: 'مسح',
    modeLabel: 'نمط البحث',
    modeExactLabel: 'مطابق تماماً',
    modeExactHint: 'يحافظ على الرسم الدقيق للحروف.',
    modeBroadLabel: 'بحث موسّع',
    modeBroadHint: 'يتجاوز التشكيل وبعض الفروق الإملائية.',
    limitLabel: 'حد النتائج',
    verifiedOnlyLabel: 'الكتب الموافقة للمطبوع فقط',
    loadingLabel: 'جارٍ البحث…',
    idleTitle: 'ابحث في نصوص الكتب',
    idleBody: 'اكتب كلمة أو عبارة بالعربية أو الأردية أو الإنجليزية لبدء البحث.',
    examplesLabel: 'أمثلة للبحث:',
    emptyTitle: 'لا توجد نتائج مطابقة',
    emptyBody: 'لم يُعثر على نص مطابق. جرّب تعديل العبارة أو اختيار البحث الموسّع.',
    emptyVerifiedHint: 'يمكنك إزالة خيار الكتب الموافقة للمطبوع لتوسيع نطاق البحث.',
    errorUnavailableTitle: 'خدمة البحث غير متاحة حالياً',
    errorUnavailableBody: 'يرجى المحاولة لاحقاً أو تصفح الكتب مباشرة من المكتبة.',
    errorGenericTitle: 'تعذر إتمام البحث',
    errorGenericBody: 'حدث خطأ أثناء الاتصال. يرجى المحاولة مرة أخرى.',
    retryButton: 'إعادة المحاولة',
    totalHitsPrefix: 'إجمالي النتائج:',
    showingLabel: 'المعروض:',
    openReaderButton: 'فتح في القارئ',
    copyCitationButton: 'نسخ الإحالة',
    copiedCitationButton: 'تم النسخ',
    badgeVerified: 'موافق للمطبوع',
    badgeDigital: 'ترقيم رقمي',
    volumePrefix: 'الجزء',
    pagePrefix: 'صفحة',
  },
  en: {
    dir: 'ltr',
    uiFont: 'var(--mk-font-english)',
    pageTitle: 'Online Search',
    pageSubtitle: 'Search full-text passages across available books in Maktabatul Kabeer.',
    backToLibrary: 'Library',
    searchInputPlaceholder: 'Enter a word, phrase, or topic…',
    searchButton: 'Search',
    clearButton: 'Clear',
    modeLabel: 'Search mode',
    modeExactLabel: 'Exact match',
    modeExactHint: 'Preserves exact Urdu and Arabic letter forms.',
    modeBroadLabel: 'Broad search',
    modeBroadHint: 'Matches across diacritics and minor spelling variants.',
    limitLabel: 'Max results',
    verifiedOnlyLabel: 'Print-verified books only',
    loadingLabel: 'Searching…',
    idleTitle: 'Search across the library',
    idleBody: 'Type an Urdu, Arabic, or English word or phrase to search indexed books.',
    examplesLabel: 'Try searching:',
    emptyTitle: 'No matching passages found',
    emptyBody: 'Try different keywords or switch to Broad search.',
    emptyVerifiedHint: 'If print-verified filtering is enabled, turn it off to search all books.',
    errorUnavailableTitle: 'Search is currently unavailable',
    errorUnavailableBody: 'Please try again shortly or browse books directly from the library.',
    errorGenericTitle: 'Could not complete search',
    errorGenericBody: 'A connection problem occurred. Please try again.',
    retryButton: 'Try again',
    totalHitsPrefix: 'Total matches:',
    showingLabel: 'Showing:',
    openReaderButton: 'Open in reader',
    copyCitationButton: 'Copy citation',
    copiedCitationButton: 'Copied',
    badgeVerified: 'Print verified',
    badgeDigital: 'Digital numbering',
    volumePrefix: 'Vol',
    pagePrefix: 'Page',
  },
};

export function getWebSearchStrings(lang: WebUiLang): WebSearchUiStrings {
  return SEARCH_STRINGS[lang] ?? SEARCH_STRINGS.ur;
}
