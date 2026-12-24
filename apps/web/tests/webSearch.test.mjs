import assert from 'node:assert/strict';
import test from 'node:test';
import {
  WebSearchError,
  buildSearchHitDeepLink,
  buildWebSearchApiUrl,
  buildWebSearchRouteUrl,
  clampSearchLimit,
  executeWebSearch,
  getWebSearchStrings,
  isLikelyUrduText,
  parseWebSearchMode,
  parseWebSearchRouteParams,
  splitSnippetWithHighlights,
} from '../src/lib/webSearch.ts';

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

test('Web Online Search builds /api/v1/search URLs with mode, clamped limit, and verified filter', () => {
  assert.equal(parseWebSearchMode('broad'), 'broad');
  assert.equal(parseWebSearchMode('BROAD'), 'broad');
  assert.equal(parseWebSearchMode('invalid'), 'exact');
  assert.equal(clampSearchLimit(0), 1);
  assert.equal(clampSearchLimit(250), 100);
  assert.equal(clampSearchLimit('50'), 50);

  const exactUrl = buildWebSearchApiUrl('https://api.example.test/', {
    query: ' علم اور کتاب ',
    mode: 'exact',
    limit: 20,
  });
  assert.ok(exactUrl.startsWith('https://api.example.test/api/v1/search?'));
  const parsedExact = new URL(exactUrl);
  assert.equal(parsedExact.searchParams.get('q'), 'علم اور کتاب');
  assert.equal(parsedExact.searchParams.get('mode'), 'exact');
  assert.equal(parsedExact.searchParams.get('limit'), '20');
  assert.equal(parsedExact.searchParams.get('is_print_verified_only'), null);

  const broadVerifiedUrl = buildWebSearchApiUrl('https://api.example.test', {
    query: 'النيات',
    mode: 'broad',
    limit: 500,
    isPrintVerifiedOnly: true,
  });
  const parsedBroad = new URL(broadVerifiedUrl);
  assert.equal(parsedBroad.searchParams.get('mode'), 'broad');
  assert.equal(parsedBroad.searchParams.get('limit'), '100');
  assert.equal(parsedBroad.searchParams.get('is_print_verified_only'), 'true');
});

test('Web Online Search round-trips shareable /search route query parameters cleanly', () => {
  const route = buildWebSearchRouteUrl({
    query: 'سنة حسنة',
    mode: 'broad',
    limit: 50,
    isPrintVerifiedOnly: true,
  });
  assert.ok(route.startsWith('/search?'));
  const url = new URL(`https://web.example.test${route}`);
  const parsed = parseWebSearchRouteParams({
    q: url.searchParams.get('q') ?? undefined,
    mode: url.searchParams.get('mode') ?? undefined,
    limit: url.searchParams.get('limit') ?? undefined,
    verified: url.searchParams.get('verified') ?? undefined,
  });
  assert.deepEqual(parsed, {
    query: 'سنة حسنة',
    mode: 'broad',
    limit: 50,
    isPrintVerifiedOnly: true,
  });

  const defaults = parseWebSearchRouteParams({});
  assert.deepEqual(defaults, {
    query: '',
    mode: 'exact',
    limit: 20,
    isPrintVerifiedOnly: false,
  });
  assert.equal(buildWebSearchRouteUrl({ query: '' }), '/search');
});

test('Web Online Search executeWebSearch short-circuits empty queries and parses hits with fail-closed verification', async () => {
  let called = 0;
  const empty = await executeWebSearch(
    { query: '   ', mode: 'broad' },
    {
      baseUrl: 'https://api.example.test',
      fetchImpl: async () => {
        called += 1;
        return jsonResponse({});
      },
    },
  );
  assert.equal(called, 0);
  assert.deepEqual(empty, { mode: 'broad', total_hits: 0, hits: [] });

  let requestedUrl = '';
  const result = await executeWebSearch(
    { query: 'النيات', mode: 'exact', limit: 20 },
    {
      baseUrl: 'https://api.example.test',
      fetchImpl: async (url) => {
        requestedUrl = url;
        return jsonResponse({
          mode: 'exact',
          total_hits: 2,
          hits: [
            {
              book_id: 'sample-ar-001',
              edition_id: 'ed-1',
              passage_id: 'p-1',
              volume_no: 1,
              printed_page_no: 3,
              snippet: 'إنما الأعمال بالنيات',
              mark_offsets: [[13, 20]],
              is_print_verified: false,
            },
            {
              book_id: 'sample-ur-002',
              edition_id: 'ed-2',
              passage_id: 'p-2',
              volume_no: null,
              printed_page_no: null,
              snippet: 'گھر میں علم اور کتاب',
              mark_offsets: [],
            },
          ],
        });
      },
    },
  );

  assert.ok(requestedUrl.includes('/api/v1/search?'));
  assert.equal(result.mode, 'exact');
  assert.equal(result.total_hits, 2);
  assert.equal(result.hits.length, 2);
  assert.equal(result.hits[0].is_print_verified, false);
  assert.equal(result.hits[1].is_print_verified, false);
  assert.equal(buildSearchHitDeepLink(result.hits[0]), '/b/sample-ar-001/v/1/p/3?ed=ed-1');
  assert.equal(buildSearchHitDeepLink(result.hits[1]), '/b/sample-ur-002/v/1/p/1?ed=ed-2');
});

test('Web Online Search surfaces typed errors for 503 index unavailable, 400 invalid request, and network failure', async () => {
  await assert.rejects(
    () =>
      executeWebSearch(
        { query: 'علم' },
        {
          baseUrl: 'https://api.example.test',
          fetchImpl: async () => new Response('search index unavailable', { status: 503 }),
        },
      ),
    (err) => err instanceof WebSearchError && err.status === 503 && err.code === 'INDEX_UNAVAILABLE',
  );

  await assert.rejects(
    () =>
      executeWebSearch(
        { query: 'علم' },
        {
          baseUrl: 'https://api.example.test',
          fetchImpl: async () => new Response('invalid mode', { status: 400 }),
        },
      ),
    (err) => err instanceof WebSearchError && err.status === 400 && err.code === 'INVALID_REQUEST',
  );

  await assert.rejects(
    () =>
      executeWebSearch(
        { query: 'علم' },
        {
          baseUrl: 'https://api.example.test',
          fetchImpl: async () => {
            throw new TypeError('offline');
          },
        },
      ),
    (err) => err instanceof WebSearchError && err.status === 0 && err.code === 'NETWORK_ERROR',
  );
});

test('Web Online Search highlights server mark_offsets and falls back cleanly to query terms while preserving Urdu letters and ZWNJ', () => {
  const fromOffsets = splitSnippetWithHighlights('إنما الأعمال بالنيات', [
    [13, 20],
    [15, 20],
  ]);
  assert.deepEqual(fromOffsets, [
    { text: 'إنما الأعمال ', highlighted: false },
    { text: 'بالنيات', highlighted: true },
  ]);

  const urduText = 'خوب\u200Cصورت گھر میں علم اور کتاب';
  const fromQuery = splitSnippetWithHighlights(urduText, [], 'خوب\u200Cصورت کتاب');
  assert.equal(fromQuery.some((s) => s.highlighted && s.text === 'خوب\u200Cصورت'), true);
  assert.equal(fromQuery.some((s) => s.highlighted && s.text === 'کتاب'), true);
  assert.equal(fromQuery.map((s) => s.text).join(''), urduText);

  assert.equal(isLikelyUrduText('گھر میں علم اور کتاب'), true);
  assert.equal(isLikelyUrduText('إنما الأعمال بالنيات'), false);
});

test('Web Online Search UI strings keep Urdu/Arabic/English zero-jargon and avoid forbidden fonts', () => {
  const forbiddenTerms = [
    'JWT',
    'SQLite',
    'Tantivy',
    'API',
    'HTTP',
    '400',
    '503',
    'FTS5',
    'Noto Nastaliq Urdu',
    'Jameel Noori',
  ];
  for (const lang of ['ur', 'ar', 'en']) {
    const strings = getWebSearchStrings(lang);
    const joined = Object.values(strings).join(' ');
    for (const term of forbiddenTerms) {
      assert.equal(
        joined.includes(term),
        false,
        `Found forbidden term "${term}" in ${lang} search strings`,
      );
    }
  }
});
