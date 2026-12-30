import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULT_LIBRARY_FILTERS,
  filterLibraryBooks,
  formatLanguageLabelUr,
  readStoredLibraryViewMode,
  writeStoredLibraryViewMode,
} from '../src/lib/libraryFilters.ts';

const SAMPLE = [
  { book_id: 'b1', edition_id: 'e1', language: 'ur', book_format: 'hybrid_pdf_unicode', is_print_verified: true },
  { book_id: 'b2', edition_id: 'e1', language: 'ar', book_format: 'unicode', is_print_verified: false },
  { book_id: 'b3', edition_id: 'e2', language: 'ur', book_format: 'pdf_only', is_print_verified: false },
];

test('filterLibraryBooks filters by language, format, and fail-closed verifiedOnly', () => {
  assert.equal(filterLibraryBooks(SAMPLE, DEFAULT_LIBRARY_FILTERS).length, 3);
  assert.deepEqual(
    filterLibraryBooks(SAMPLE, { ...DEFAULT_LIBRARY_FILTERS, language: 'ur' }).map((b) => b.book_id),
    ['b1', 'b3'],
  );
  assert.deepEqual(
    filterLibraryBooks(SAMPLE, { ...DEFAULT_LIBRARY_FILTERS, format: 'unicode' }).map((b) => b.book_id),
    ['b2'],
  );
  // Fail-closed: verifiedOnly without explicit attested set returns empty even if raw flag is true.
  assert.equal(
    filterLibraryBooks(SAMPLE, { ...DEFAULT_LIBRARY_FILTERS, verifiedOnly: true }).length,
    0,
  );
  assert.deepEqual(
    filterLibraryBooks(
      SAMPLE,
      { ...DEFAULT_LIBRARY_FILTERS, verifiedOnly: true },
      new Set(['b1::e1']),
    ).map((b) => b.book_id),
    ['b1'],
  );
});

test('library view mode storage defaults to grid and persists table', () => {
  const mem = new Map();
  const storage = {
    getItem: (k) => mem.get(k) ?? null,
    setItem: (k, v) => mem.set(k, v),
  };
  assert.equal(readStoredLibraryViewMode(storage), 'grid');
  writeStoredLibraryViewMode('table', storage);
  assert.equal(readStoredLibraryViewMode(storage), 'table');
  assert.equal(formatLanguageLabelUr('ur'), 'اردو');
  assert.equal(formatLanguageLabelUr('ar'), 'عربی');
});
