import assert from 'node:assert/strict';
import test from 'node:test';
import {
  buildDictionaryLookupUrl,
  isDictionaryLookupEnabled,
  lookupDictionaryTerm,
} from '../src/lib/dictionary.ts';

test('MKB-40 enables dictionary lookup ONLY in Unicode reading modes', () => {
  assert.equal(isDictionaryLookupEnabled('unicode', 'unicode'), true);
  assert.equal(isDictionaryLookupEnabled('unicode', 'pdf'), true);
  assert.equal(isDictionaryLookupEnabled('hybrid_pdf_unicode', 'unicode'), true);
  assert.equal(isDictionaryLookupEnabled('hybrid_pdf_unicode', 'pdf'), false);
  assert.equal(isDictionaryLookupEnabled('pdf_only', 'pdf'), false);
  assert.equal(isDictionaryLookupEnabled('pdf_only', 'unicode'), false);
  assert.equal(isDictionaryLookupEnabled('pdf_with_toc_index', 'pdf'), false);
  assert.equal(isDictionaryLookupEnabled('pdf_with_toc_index', 'unicode'), false);
});

test('MKB-40 buildDictionaryLookupUrl clamps limit and encodes query', () => {
  const url = buildDictionaryLookupUrl('https://maktaba-app.duckdns.org/', 'علم', 'broad', 99);
  assert.equal(
    url,
    'https://maktaba-app.duckdns.org/api/v1/dictionary?q=%D8%B9%D9%84%D9%85&mode=broad&limit=50',
  );
});

test('MKB-40 lookupDictionaryTerm short-circuits empty query and parses hits', async () => {
  const empty = await lookupDictionaryTerm('https://example.org', '   ');
  assert.deepEqual(empty, { mode: 'exact', hits: [] });

  const mockFetch = async () => ({
    ok: true,
    status: 200,
    json: async () => ({
      mode: 'exact',
      hits: [
        {
          entry_id: 'd-1',
          book_id: 'dict-ar-001',
          passage_id: 'p-1',
          headword_display: 'علم',
          root_ar: 'ع ل م',
          score: 1.5,
        },
      ],
    }),
  });
  const res = await lookupDictionaryTerm('https://example.org', 'علم', 'exact', 10, mockFetch);
  assert.equal(res.hits.length, 1);
  assert.equal(res.hits[0].root_ar, 'ع ل م');
});
