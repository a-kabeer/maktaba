import assert from 'node:assert/strict';
import test from 'node:test';
import {
  WEB_THEMES,
  buildBookDeepLink,
  formatBookTypeLabel,
  formatWebHawalaCitation,
  parseBookRouteParams,
  resolvePdfPageFromMappings,
  resolveWebReaderControls,
  stripHarakatForDisplay,
} from '../src/lib/reader.ts';

test('F-108 parseBookRouteParams validates bookId and clamps vol/page >= 1', () => {
  const ok = parseBookRouteParams({
    bookId: 'sample-ur_002',
    vol: '2',
    page: '45',
  });
  assert.deepEqual(ok, {
    bookId: 'sample-ur_002',
    volumeNo: 2,
    pageNo: 45,
    valid: true,
  });

  const clamped = parseBookRouteParams({
    bookId: 'sample-ar-001',
    vol: '0',
    page: '-7',
  });
  assert.deepEqual(clamped, {
    bookId: 'sample-ar-001',
    volumeNo: 1,
    pageNo: 1,
    valid: true,
  });

  const badId = parseBookRouteParams({
    bookId: '../etc/passwd',
    vol: '1',
    page: '1',
  });
  assert.equal(badId.valid, false);
});

test('F-108 buildBookDeepLink builds canonical universal deep-link URLs', () => {
  assert.equal(
    buildBookDeepLink('sample-ar-001', 1, 3),
    '/b/sample-ar-001/v/1/p/3',
  );
  assert.equal(
    buildBookDeepLink('sample-ur-002', 2, 12, 'ed-1'),
    '/b/sample-ur-002/v/2/p/12?ed=ed-1',
  );
  assert.equal(
    buildBookDeepLink('sample-ur-002', 0, -5, '  '),
    '/b/sample-ur-002/v/1/p/1',
  );
});

test('F-106 formatBookTypeLabel maps all 4 canonical book formats to Urdu labels', () => {
  assert.equal(formatBookTypeLabel('unicode'), 'متن');
  assert.equal(formatBookTypeLabel('pdf_only'), 'PDF');
  assert.equal(formatBookTypeLabel('hybrid_pdf_unicode'), 'متن + PDF');
  assert.equal(formatBookTypeLabel('pdf_with_toc_index'), 'PDF + فہرستِ مضامین');
});

test('F-106 stripHarakatForDisplay strips Arabic tashkeel while preserving Urdu letters and ZWNJ', () => {
  const sample = 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ — گھر، ہم، ھ، ة، ے، ں، ۂ، می\u200Cخواہم';
  assert.equal(stripHarakatForDisplay(sample, false), sample);

  const stripped = stripHarakatForDisplay(sample, true);
  assert.equal(stripped.includes('\u064E'), false);
  assert.equal(stripped.includes('\u0650'), false);
  assert.equal(stripped.includes('\u0651'), false);
  assert.equal(stripped.includes('ہ'), true);
  assert.equal(stripped.includes('ھ'), true);
  assert.equal(stripped.includes('ة'), true);
  assert.equal(stripped.includes('ے'), true);
  assert.equal(stripped.includes('ں'), true);
  assert.equal(stripped.includes('ۂ'), true);
  assert.equal(stripped.includes('\u200C'), true);
});

test('F-106 resolvePdfPageFromMappings prioritizes passageId then (vol, printedPage)', () => {
  const mappings = [
    {
      pdf_edition_id: 'pdf-1',
      passage_id: 'p-10',
      volume_no: 1,
      printed_page_no: 3,
      pdf_page_no: 14,
    },
    {
      pdf_edition_id: 'pdf-1',
      passage_id: null,
      volume_no: 2,
      printed_page_no: 8,
      pdf_page_no: 29,
    },
  ];

  assert.equal(
    resolvePdfPageFromMappings(mappings, { passageId: 'p-10', volumeNo: 2, printedPageNo: 8 }),
    14,
  );
  assert.equal(
    resolvePdfPageFromMappings(mappings, { passageId: 'missing', volumeNo: 2, printedPageNo: 8 }),
    29,
  );
  assert.equal(
    resolvePdfPageFromMappings(mappings, { passageId: 'missing', volumeNo: 9, printedPageNo: 99 }),
    null,
  );
});

test('F-106 resolveWebReaderControls enforces format-conditional UI controls', () => {
  const pdfOnly = resolveWebReaderControls({
    bookFormat: 'pdf_only',
    activeMode: 'pdf',
    hasPdfArtifact: true,
    hasVerifiedPageMapping: false,
    hasTocNodes: false,
    hasFootnotes: true,
  });
  assert.equal(pdfOnly.isPdfActive, true);
  assert.equal(pdfOnly.showHarakatToggle, false);
  assert.equal(pdfOnly.showModeSwitch, false);
  assert.equal(pdfOnly.showFootnotes, false);

  const hybridReady = resolveWebReaderControls({
    bookFormat: 'hybrid_pdf_unicode',
    activeMode: 'unicode',
    hasPdfArtifact: true,
    hasVerifiedPageMapping: true,
    hasTocNodes: true,
    hasFootnotes: true,
  });
  assert.equal(hybridReady.isUnicodeActive, true);
  assert.equal(hybridReady.showHarakatToggle, true);
  assert.equal(hybridReady.showModeSwitch, true);
  assert.equal(hybridReady.showToc, true);
  assert.equal(hybridReady.showFootnotes, true);

  assert.equal(WEB_THEMES.length, 4);
});

test('F-107 formatWebHawalaCitation enforces fail-closed AMD-02 and format-aware page labels', () => {
  const unverified = formatWebHawalaCitation({
    quoteText: 'إنما الأعمال بالنيات',
    bookTitle: 'صحيح البخاري',
    authorName: 'الإمام البخاري',
    bookFormat: 'unicode',
    volumeNo: 1,
    printedPageNo: 3,
    isPrintVerified: false,
    editionLabel: 'طبع اول',
  });
  assert.equal(unverified.includes('موافق للمطبوع'), false);
  assert.equal(unverified.includes('ج 1 ص 3'), true);

  const verified = formatWebHawalaCitation({
    quoteText: 'إنما الأعمال بالنيات',
    bookTitle: 'صحيح البخاري',
    bookFormat: 'unicode',
    volumeNo: 1,
    printedPageNo: 3,
    isPrintVerified: true,
    editionLabel: 'طبع اول',
    deepLinkUrl: 'https://maktabatulkabeer.example.org/b/sample-ar-001/v/1/p/3',
  });
  assert.equal(verified.includes('[موافق للمطبوع · طبع اول]'), true);
  assert.equal(verified.includes('/b/sample-ar-001/v/1/p/3'), true);

  const pdfOnly = formatWebHawalaCitation({
    quoteText: '',
    bookTitle: 'سیرت PDF',
    bookFormat: 'pdf_only',
    pdfPageNo: 42,
    isPrintVerified: false,
  });
  assert.equal(pdfOnly, 'سیرت PDF PDF ص 42');
});
