export type LibraryViewMode = 'grid' | 'table';
export type LibraryLanguageFilter = 'all' | 'ur' | 'ar';
export type LibraryFormatFilter =
  | 'all'
  | 'unicode'
  | 'hybrid_pdf_unicode'
  | 'pdf_only'
  | 'pdf_with_toc_index';

export interface LibraryFilterState {
  language: LibraryLanguageFilter;
  format: LibraryFormatFilter;
  verifiedOnly: boolean;
}

export interface FilterableBookItem {
  book_id: string;
  edition_id: string;
  language: 'ar' | 'ur' | 'en';
  book_format: string;
  is_print_verified: boolean;
}

export const LIBRARY_VIEW_STORAGE_KEY = 'mk_web_library_view_mode';

export const DEFAULT_LIBRARY_FILTERS: LibraryFilterState = {
  language: 'all',
  format: 'all',
  verifiedOnly: false,
};

export function filterLibraryBooks<T extends FilterableBookItem>(
  books: readonly T[],
  filters: LibraryFilterState,
  verifiedKeys?: ReadonlySet<string>,
): T[] {
  return books.filter((book) => {
    if (filters.language !== 'all' && book.language !== filters.language) {
      return false;
    }
    if (filters.format !== 'all' && book.book_format !== filters.format) {
      return false;
    }
    if (filters.verifiedOnly) {
      const key = `${book.book_id}::${book.edition_id}`;
      const isVerified = verifiedKeys ? verifiedKeys.has(key) : false;
      if (!isVerified) return false;
    }
    return true;
  });
}

export function readStoredLibraryViewMode(
  storage?: Pick<Storage, 'getItem'> | null,
): LibraryViewMode {
  try {
    const raw = storage?.getItem(LIBRARY_VIEW_STORAGE_KEY);
    return raw === 'table' || raw === 'grid' ? raw : 'grid';
  } catch {
    return 'grid';
  }
}

export function writeStoredLibraryViewMode(
  mode: LibraryViewMode,
  storage?: Pick<Storage, 'setItem'> | null,
): void {
  try {
    storage?.setItem(LIBRARY_VIEW_STORAGE_KEY, mode);
  } catch {
    // Ignore storage errors in restricted browsing contexts.
  }
}

export function formatLanguageLabelUr(language: 'ar' | 'ur' | 'en'): string {
  switch (language) {
    case 'ur':
      return 'اردو';
    case 'ar':
      return 'عربی';
    default:
      return 'انگریزی';
  }
}
