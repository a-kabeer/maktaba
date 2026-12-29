import assert from 'node:assert/strict';
import test from 'node:test';
import {
  BACKUP_CATEGORIES,
  buildOcrTypoReport,
  buildSelectiveBackup,
  computeLibraryStats,
  validateBackupArchive,
} from '../src/lib/backupAndStats.ts';

test('MKB-16 supports all 12 selective backup categories and validates backup-v1 safely', () => {
  assert.equal(BACKUP_CATEGORIES.length, 12);

  const archive = buildSelectiveBackup(
    {
      bookmarks: [{ id: 'bm-1' }],
      notebooks: [{ id: 'nb-1' }],
      highlights: [{ id: 'hl-1' }],
    },
    ['bookmarks', 'notebooks'],
    '2026-12-29T12:00:00Z',
  );
  assert.equal(archive.schema_version, 'backup-v1');
  assert.deepEqual(Object.keys(archive.categories), ['bookmarks', 'notebooks']);

  const validated = validateBackupArchive(archive);
  assert.ok(validated);
  assert.equal(validated.categories.bookmarks?.length, 1);
  assert.equal(validateBackupArchive({ schema_version: 'unknown' }), null);
});

test('MKB-16 computeLibraryStats counts languages and strict AMD-02 verification', () => {
  const stats = computeLibraryStats(
    [
      { language: 'ur', isPrintVerified: true, hasProvenance: true },
      { language: 'ur', isPrintVerified: true, hasProvenance: false }, // fail-closed!
      { language: 'ar', isPrintVerified: false, hasProvenance: false },
    ],
    5,
    3,
  );
  assert.equal(stats.totalBooks, 3);
  assert.equal(stats.urduBooks, 2);
  assert.equal(stats.arabicBooks, 1);
  assert.equal(stats.printVerifiedBooks, 1);
  assert.equal(stats.digitalPaginationBooks, 2);
  assert.equal(stats.notesCount, 5);
  assert.equal(stats.bookmarksCount, 3);
});

test('MKB-16 buildOcrTypoReport anchors reports to edition and page coordinates', () => {
  const report = buildOcrTypoReport({
    bookId: 'dummy-ur-001',
    editionId: 'ed-syn-1',
    version: 1,
    pdfPageNo: 7,
    excerpt: 'نمونہ عبارت',
    note: 'حرف کی تصحیح درکار ہے',
    reportedAtIso: '2026-12-29T12:00:00Z',
  });
  assert.equal(report.schema_version, 'typo-report-v1');
  assert.equal(report.book_id, 'dummy-ur-001');
  assert.equal(report.edition_id, 'ed-syn-1');
  assert.equal(report.version, 1);
  assert.equal(report.pdf_page_no, 7);

  assert.throws(() =>
    buildOcrTypoReport({
      bookId: 'dummy-ur-001',
      editionId: 'ed-syn-1',
      version: 1,
      pdfPageNo: 0,
      excerpt: 'x',
      note: '',
    }),
  );
});
