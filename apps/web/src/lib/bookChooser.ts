export type ChooserSearchScope = 'title' | 'title_author' | 'title_author_card';

export interface ChooserSearchScopeOption {
  value: ChooserSearchScope;
  labelUr: string;
}

export const CHOOSER_SEARCH_SCOPE_OPTIONS: readonly ChooserSearchScopeOption[] = [
  { value: 'title', labelUr: 'صرف عنوان' },
  { value: 'title_author', labelUr: 'عنوان اور مصنف' },
  { value: 'title_author_card', labelUr: 'عنوان، مصنف اور کارڈ' },
];

export type PrintParityStatus =
  | 'VERIFIED'
  | 'PARTIAL'
  | 'NOT_VERIFIED'
  | 'MISMATCH';

export interface ChooserBookLike {
  book_id: string;
  edition_id: string;
  title: string;
  language: 'ar' | 'ur' | 'en';
  book_format: string;
  is_print_verified: boolean;
  print_parity_status?: PrintParityStatus | null;
  author_name?: string | null;
  category_name?: string | null;
  edition_label?: string | null;
  publisher_id?: string | null;
  publisher_name?: string | null;
  source_hash?: string | null;
  volume_count?: number;
  page_count?: number | null;
  excerpt?: string;
}

export interface BookVerificationBadge {
  verified: boolean;
  variant: 'verified' | 'digital';
  labelUr: 'موافق للمطبوع' | 'ترقيم رقمي';
  missingConditions: string[];
}

export interface ResolveVerificationOptions {
  /**
   * Whether the catalog manifest Ed25519 signature has been cryptographically
   * verified in the current session. Strictly fails closed (false) when omitted.
   */
  manifestSignatureVerified?: boolean;
}

function hasNonEmptyText(value: string | null | undefined): boolean {
  return typeof value === 'string' && value.trim().length > 0;
}

/**
 * Formats an optional metadata string for display without inventing placeholder
 * data when the authoritative API payload omits the field.
 */
export function formatMetadataField(value: string | null | undefined): string {
  return hasNonEmptyText(value) ? value!.trim() : '—';
}

/**
 * Resolves the authoritative AMD-02 print-parity badge state for a catalog book.
 * Strictly fails closed to `ترقيم رقمي` (`digital`) whenever manifest signature
 * verification or any required provenance field is absent or unverified.
 */
export function resolveBookVerificationBadge(
  book: Pick<
    ChooserBookLike,
    | 'is_print_verified'
    | 'print_parity_status'
    | 'edition_label'
    | 'publisher_id'
    | 'source_hash'
  >,
  options: ResolveVerificationOptions = {},
): BookVerificationBadge {
  const missingConditions: string[] = [];

  if (options.manifestSignatureVerified !== true) {
    missingConditions.push('manifest_signature');
  }
  if (book.is_print_verified !== true) {
    missingConditions.push('is_print_verified');
  }
  if (
    book.print_parity_status !== undefined &&
    book.print_parity_status !== null &&
    book.print_parity_status !== 'VERIFIED'
  ) {
    missingConditions.push('print_parity_status');
  }
  if (!hasNonEmptyText(book.edition_label)) {
    missingConditions.push('edition_label');
  }
  if (!hasNonEmptyText(book.publisher_id)) {
    missingConditions.push('publisher_id');
  }
  if (!hasNonEmptyText(book.source_hash)) {
    missingConditions.push('source_hash');
  }

  const verified = missingConditions.length === 0;
  return {
    verified,
    variant: verified ? 'verified' : 'digital',
    labelUr: verified ? 'موافق للمطبوع' : 'ترقيم رقمي',
    missingConditions,
  };
}

/**
 * Filters catalog books for the F10 Book Chooser across the 3 specified scopes:
 * - `title`: matches title only
 * - `title_author`: matches title or authoritative author_name
 * - `title_author_card`: matches title, author_name, category_name, publisher_name,
 *   edition_label, or excerpt (full book card metadata)
 */
export function filterChooserBooks<T extends ChooserBookLike>(
  books: readonly T[],
  query: string,
  scope: ChooserSearchScope,
): T[] {
  const q = query.trim().toLowerCase();
  if (!q) return [...books];

  return books.filter((book) => {
    if (book.title.toLowerCase().includes(q)) return true;
    if (scope === 'title') return false;

    const author = (book.author_name ?? '').toLowerCase();
    if (author.includes(q)) return true;
    if (scope === 'title_author') return false;

    const cardFields = [
      book.category_name ?? '',
      book.publisher_name ?? '',
      book.edition_label ?? '',
      book.excerpt ?? '',
    ]
      .join(' ')
      .toLowerCase();
    return cardFields.includes(q);
  });
}
