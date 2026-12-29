import assert from 'node:assert/strict';
import test from 'node:test';
import {
  exportNotesAsHtml,
  exportNotesAsMarkdown,
  filterBooksForChooser,
  filterSearchWithinResults,
} from '../src/lib/researchExports.ts';

const SAMPLE_BOOKS = [
  {
    bookId: 'dummy-ur-001',
    editionId: 'ed-1',
    title: 'تفسیر و حدیث کے اصول',
    author: 'مولانا تجرباتی',
    language: 'ur',
    bookFormat: 'hybrid_pdf_unicode',
    isPrintVerified: true,
    hasProvenance: true,
  },
  {
    bookId: 'dummy-ar-001',
    editionId: 'ed-1',
    title: 'مختصر الفقه الإسلامي',
    author: 'المؤلف التجريبي',
    language: 'ar',
    bookFormat: 'unicode',
    isPrintVerified: false,
    hasProvenance: false,
  },
];

test('MKB-6 filterBooksForChooser filters by query and language', () => {
  assert.equal(filterBooksForChooser(SAMPLE_BOOKS, '', 'all').length, 2);
  assert.equal(filterBooksForChooser(SAMPLE_BOOKS, '', 'ur').length, 1);
  assert.equal(filterBooksForChooser(SAMPLE_BOOKS, 'الفقه', 'all')[0].bookId, 'dummy-ar-001');
  assert.equal(filterBooksForChooser(SAMPLE_BOOKS, 'مولانا', 'ur')[0].bookId, 'dummy-ur-001');
  assert.equal(filterBooksForChooser(SAMPLE_BOOKS, 'missing', 'all').length, 0);
});

test('MKB-13 filterSearchWithinResults preserves distinct Urdu/Arabic letters', () => {
  const results = [
    { passage_id: 'p1', body_display: 'بہت عمدہ کتاب ہے۔' }, // Urdu ہ U+06C1
    { passage_id: 'p2', body_display: 'بھت عمدہ کتاب ہے۔' }, // Urdu ھ U+06BE
    { passage_id: 'p3', body_display: 'السنة النبوية' },     // Arabic ة U+0629
  ];
  // Must NOT fold ہ (U+06C1) into ھ (U+06BE)
  const hehGoal = filterSearchWithinResults(results, 'بہت');
  assert.deepEqual(hehGoal.map((r) => r.passage_id), ['p1']);
  // Must NOT fold ة (U+0629) into ه (U+0647)
  assert.equal(filterSearchWithinResults(results, 'السنه').length, 0);
  assert.equal(filterSearchWithinResults(results, 'السنة').length, 1);
});

test('MKB-15 exportNotesAsMarkdown and exportNotesAsHtml generate RTL safe output', () => {
  const notes = [
    {
      id: 'n1',
      book_id: 'dummy-ur-001',
      pdf_page_no: 12,
      body_markdown: 'پہلا نوٹ <script>alert(1)</script>',
      updated_at: '2026-12-29T12:00:00Z',
    },
  ];
  const md = exportNotesAsMarkdown(notes, {
    notebookTitle: 'تحقیقی مذکرات',
    exportedAtIso: '2026-12-29T12:00:00Z',
  });
  assert.ok(md.includes('# تحقیقی مذکرات'));
  assert.ok(md.includes('## dummy-ur-001 — ص 12'));

  const html = exportNotesAsHtml(notes, {
    notebookTitle: 'تحقیقی مذکرات',
    lang: 'ur',
    exportedAtIso: '2026-12-29T12:00:00Z',
  });
  assert.ok(html.includes('dir="rtl"'));
  assert.ok(html.includes('Mehr Nastaliq Web'));
  assert.ok(!html.includes('Noto Nastaliq Urdu'));
  assert.ok(!html.includes('<script>alert(1)</script>'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
});
