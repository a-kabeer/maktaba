export const BACKUP_CATEGORIES = [
  'highlights',
  'comments',
  'bookmarks',
  'favorites',
  'custom_citation_titles',
  'notebooks',
  'reading_positions',
  'reading_history',
  'saved_scopes',
  'reading_sessions',
  'settings',
  'ignored_books',
] as const;

export type BackupCategory = (typeof BACKUP_CATEGORIES)[number];

export interface SelectiveBackupArchive {
  schema_version: 'backup-v1';
  created_at: string;
  categories: Partial<Record<BackupCategory, unknown[]>>;
}

export interface LibraryStatsSummary {
  totalBooks: number;
  urduBooks: number;
  arabicBooks: number;
  englishBooks: number;
  printVerifiedBooks: number;
  digitalPaginationBooks: number;
  notesCount: number;
  bookmarksCount: number;
}

export interface OcrTypoReportInput {
  bookId: string;
  editionId: string;
  version: number;
  pdfPageNo: number;
  excerpt: string;
  note: string;
  reportedAtIso?: string;
}

export interface OcrTypoReportPayload {
  schema_version: 'typo-report-v1';
  book_id: string;
  edition_id: string;
  version: number;
  pdf_page_no: number;
  excerpt: string;
  note: string;
  reported_at: string;
}

/**
 * Builds a selective `backup-v1` archive containing only the requested categories.
 */
export function buildSelectiveBackup(
  source: Partial<Record<BackupCategory, readonly unknown[]>>,
  selectedCategories: readonly BackupCategory[],
  createdAtIso = new Date().toISOString(),
): SelectiveBackupArchive {
  const categories: Partial<Record<BackupCategory, unknown[]>> = {};
  const allowed = new Set<BackupCategory>(BACKUP_CATEGORIES);
  for (const cat of selectedCategories) {
    if (!allowed.has(cat)) continue;
    const rows = source[cat];
    categories[cat] = Array.isArray(rows) ? [...rows] : [];
  }
  return {
    schema_version: 'backup-v1',
    created_at: createdAtIso,
    categories,
  };
}

/**
 * Validates an imported `backup-v1` archive safely without throwing on malformed input.
 */
export function validateBackupArchive(raw: unknown): SelectiveBackupArchive | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const rec = raw as Record<string, unknown>;
  if (rec.schema_version !== 'backup-v1') return null;
  if (typeof rec.created_at !== 'string' || !rec.created_at.trim()) return null;
  if (!rec.categories || typeof rec.categories !== 'object' || Array.isArray(rec.categories)) {
    return null;
  }
  const allowed = new Set<string>(BACKUP_CATEGORIES);
  const categories: Partial<Record<BackupCategory, unknown[]>> = {};
  for (const [key, value] of Object.entries(rec.categories as Record<string, unknown>)) {
    if (!allowed.has(key) || !Array.isArray(value)) continue;
    categories[key as BackupCategory] = [...value];
  }
  return {
    schema_version: 'backup-v1',
    created_at: rec.created_at,
    categories,
  };
}

export function computeLibraryStats(
  books: ReadonlyArray<{ language: 'ur' | 'ar' | 'en'; isPrintVerified: boolean; hasProvenance: boolean }>,
  notesCount = 0,
  bookmarksCount = 0,
): LibraryStatsSummary {
  let urduBooks = 0;
  let arabicBooks = 0;
  let englishBooks = 0;
  let printVerifiedBooks = 0;
  for (const book of books) {
    if (book.language === 'ur') urduBooks += 1;
    else if (book.language === 'ar') arabicBooks += 1;
    else englishBooks += 1;
    if (book.isPrintVerified && book.hasProvenance) {
      printVerifiedBooks += 1;
    }
  }
  return {
    totalBooks: books.length,
    urduBooks,
    arabicBooks,
    englishBooks,
    printVerifiedBooks,
    digitalPaginationBooks: books.length - printVerifiedBooks,
    notesCount: Math.max(0, Math.trunc(notesCount)),
    bookmarksCount: Math.max(0, Math.trunc(bookmarksCount)),
  };
}

/**
 * Builds a structured OCR/Text typo report anchored to exact edition coordinates.
 */
export function buildOcrTypoReport(input: OcrTypoReportInput): OcrTypoReportPayload {
  const bookId = input.bookId.trim();
  const editionId = input.editionId.trim();
  const excerpt = input.excerpt.trim();
  const note = input.note.trim();
  if (!bookId || !editionId) {
    throw new Error('book_id and edition_id are required for a typo report');
  }
  if (!Number.isInteger(input.version) || input.version < 1) {
    throw new Error('version must be a positive integer');
  }
  if (!Number.isInteger(input.pdfPageNo) || input.pdfPageNo < 1) {
    throw new Error('pdf_page_no must be a positive integer');
  }
  if (!excerpt && !note) {
    throw new Error('excerpt or note is required for a typo report');
  }
  return {
    schema_version: 'typo-report-v1',
    book_id: bookId,
    edition_id: editionId,
    version: input.version,
    pdf_page_no: input.pdfPageNo,
    excerpt,
    note,
    reported_at: input.reportedAtIso ?? new Date().toISOString(),
  };
}
