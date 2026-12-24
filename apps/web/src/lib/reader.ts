export type WebThemeName = 'light' | 'sepia' | 'dark' | 'amoled';

export interface WebThemeOption {
  id: WebThemeName;
  labelUr: string;
}

export const WEB_THEMES: readonly WebThemeOption[] = [
  { id: 'light', labelUr: 'روشن' },
  { id: 'sepia', labelUr: 'سیپیا' },
  { id: 'dark', labelUr: 'تاریک' },
  { id: 'amoled', labelUr: 'سیاہ' },
] as const;

export type WebBookFormat =
  | 'unicode'
  | 'pdf_only'
  | 'hybrid_pdf_unicode'
  | 'pdf_with_toc_index';

export type WebReaderMode = 'unicode' | 'pdf';

export interface ParsedBookRoute {
  bookId: string;
  volumeNo: number;
  pageNo: number;
  valid: boolean;
}

export interface PageMappingLike {
  pdf_edition_id: string;
  passage_id: string | null;
  volume_no: number | null;
  printed_page_no: number | null;
  pdf_page_no: number;
}

export interface WebReaderControlsInput {
  bookFormat: WebBookFormat;
  activeMode: WebReaderMode;
  hasPdfArtifact: boolean;
  hasVerifiedPageMapping: boolean;
  hasTocNodes: boolean;
  hasFootnotes: boolean;
}

export interface WebReaderControls {
  isUnicodeActive: boolean;
  isPdfActive: boolean;
  showHarakatToggle: boolean;
  showModeSwitch: boolean;
  showToc: boolean;
  showFootnotes: boolean;
}

export interface WebHawalaCitationInput {
  quoteText: string;
  bookTitle: string;
  authorName?: string | null;
  bookFormat: WebBookFormat;
  volumeNo?: number | null;
  printedPageNo?: number | null;
  pdfPageNo?: number | null;
  isPrintVerified: boolean;
  editionLabel?: string | null;
  deepLinkUrl?: string | null;
}

const BOOK_ID_PATTERN = /^[a-zA-Z0-9_-]+$/;
const HARAKAT_REGEX = /[\u064B-\u065F\u0670]/g;

export function parsePositiveInt(
  raw: string | number | null | undefined,
  fallback = 1,
): number {
  if (typeof raw === 'number') {
    return Number.isInteger(raw) && raw >= 1 ? raw : fallback;
  }
  if (typeof raw === 'string') {
    const trimmed = raw.trim();
    if (!/^\d+$/.test(trimmed)) return fallback;
    const parsed = Number.parseInt(trimmed, 10);
    return Number.isFinite(parsed) && parsed >= 1 ? parsed : fallback;
  }
  return fallback;
}

/**
 * Parses and validates universal deep-link route parameters `/b/:bookId/v/:vol/p/:page`.
 */
export function parseBookRouteParams(params: {
  bookId: string;
  vol: string;
  page: string;
}): ParsedBookRoute {
  let decodedBookId = params.bookId;
  try {
    decodedBookId = decodeURIComponent(params.bookId);
  } catch {
    decodedBookId = params.bookId;
  }
  const bookId = decodedBookId.trim();
  const volumeNo = parsePositiveInt(params.vol, 1);
  const pageNo = parsePositiveInt(params.page, 1);
  return {
    bookId,
    volumeNo,
    pageNo,
    valid: BOOK_ID_PATTERN.test(bookId),
  };
}

/**
 * Builds the canonical cross-platform deep-link path `/b/:bookId/v/:vol/p/:page`.
 */
export function buildBookDeepLink(
  bookId: string,
  volumeNo: number,
  pageNo: number,
  editionId?: string | null,
): string {
  const safeVol = Math.max(1, Math.trunc(volumeNo) || 1);
  const safePage = Math.max(1, Math.trunc(pageNo) || 1);
  const base = `/b/${encodeURIComponent(bookId)}/v/${safeVol}/p/${safePage}`;
  const trimmedEd = editionId?.trim();
  return trimmedEd ? `${base}?ed=${encodeURIComponent(trimmedEd)}` : base;
}

export function formatBookTypeLabel(fmt: string): string {
  switch (fmt) {
    case 'unicode':
      return 'متن';
    case 'pdf_only':
      return 'PDF';
    case 'hybrid_pdf_unicode':
      return 'متن + PDF';
    case 'pdf_with_toc_index':
      return 'PDF + فہرستِ مضامین';
    default:
      return fmt;
  }
}

/**
 * Strips Arabic diacritical marks (tashkeel/harakat) for display while strictly
 * preserving Urdu letters (`ہ`, `ھ`, `ة`, `ے`, `ں`, `ۂ`) and ZWNJ (`\u200C`).
 */
export function stripHarakatForDisplay(text: string, hideHarakat: boolean): string {
  if (!hideHarakat) return text;
  return text.replace(HARAKAT_REGEX, '');
}

/**
 * Resolves the corresponding PDF page number from `page_mappings` for a given
 * passage ID or `(volumeNo, printedPageNo)` coordinate.
 */
export function resolvePdfPageFromMappings(
  mappings: readonly PageMappingLike[],
  target: {
    passageId?: string | null;
    volumeNo?: number | null;
    printedPageNo?: number | null;
  },
): number | null {
  if (target.passageId) {
    const byPassage = mappings.find((m) => m.passage_id === target.passageId);
    if (byPassage) return byPassage.pdf_page_no;
  }
  if (target.volumeNo != null && target.printedPageNo != null) {
    const byCoord = mappings.find(
      (m) =>
        m.volume_no === target.volumeNo &&
        m.printed_page_no === target.printedPageNo,
    );
    if (byCoord) return byCoord.pdf_page_no;
  }
  return null;
}

/**
 * Format-conditional reader control visibility matrix (`F-106` AC #1–#2).
 */
export function resolveWebReaderControls(
  input: WebReaderControlsInput,
): WebReaderControls {
  const isUnicodeActive =
    input.bookFormat === 'unicode' ||
    (input.bookFormat === 'hybrid_pdf_unicode' && input.activeMode === 'unicode');
  const isPdfActive =
    input.bookFormat === 'pdf_only' ||
    input.bookFormat === 'pdf_with_toc_index' ||
    (input.bookFormat === 'hybrid_pdf_unicode' && input.activeMode === 'pdf');

  return {
    isUnicodeActive,
    isPdfActive,
    showHarakatToggle: isUnicodeActive,
    showModeSwitch:
      input.bookFormat === 'hybrid_pdf_unicode' &&
      input.hasPdfArtifact &&
      input.hasVerifiedPageMapping,
    showToc: input.bookFormat === 'pdf_with_toc_index' || input.hasTocNodes,
    showFootnotes: isUnicodeActive && input.hasFootnotes,
  };
}

/**
 * Formats a scholarly Urdu/Arabic citation (`حوالہ`) with strict fail-closed AMD-02
 * enforcement: `[موافق للمطبوع]` is emitted ONLY when `isPrintVerified` is true.
 */
export function formatWebHawalaCitation(input: WebHawalaCitationInput): string {
  const parts: string[] = [];
  const trimmedQuote = input.quoteText.trim();
  if (trimmedQuote) {
    parts.push(trimmedQuote, '—');
  }
  parts.push(input.bookTitle.trim());

  const trimmedAuthor = input.authorName?.trim();
  if (trimmedAuthor) {
    parts.push(`(${trimmedAuthor})`);
  }

  const isPdfFormat =
    input.bookFormat === 'pdf_only' || input.bookFormat === 'pdf_with_toc_index';

  if (isPdfFormat) {
    if (input.pdfPageNo != null) {
      parts.push(`PDF ص ${input.pdfPageNo}`);
    }
  } else {
    if (input.volumeNo != null) {
      parts.push(`ج ${input.volumeNo}`);
    }
    if (input.printedPageNo != null) {
      parts.push(`ص ${input.printedPageNo}`);
    } else if (input.pdfPageNo != null) {
      parts.push(`PDF ص ${input.pdfPageNo}`);
    }
  }

  if (input.isPrintVerified) {
    const trimmedEdition = input.editionLabel?.trim();
    parts.push(
      trimmedEdition ? `[موافق للمطبوع · ${trimmedEdition}]` : '[موافق للمطبوع]',
    );
  }

  const trimmedUrl = input.deepLinkUrl?.trim();
  if (trimmedUrl) {
    parts.push(trimmedUrl);
  }

  return parts.join(' ');
}
