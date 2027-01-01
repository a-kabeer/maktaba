import test from 'node:test';
import assert from 'node:assert/strict';
import {
  CHOOSER_SEARCH_SCOPE_OPTIONS,
  filterChooserBooks,
  formatMetadataField,
  resolveBookVerificationBadge,
} from '../src/lib/bookChooser.ts';

const SAMPLE_BOOKS = [
  {
    book_id: 'ur-seerah-001',
    edition_id: 'ed-01',
    title: 'سیرتِ طیبہ',
    language: 'ur',
    book_format: 'hybrid_pdf_unicode',
    is_print_verified: true,
    print_parity_status: 'VERIFIED',
    author_name: 'مولانا شبلی نعمانی',
    category_name: 'سیرت و تاریخ',
    edition_label: 'طبع اول ۱۴۴۵ھ',
    publisher_id: 'pub-darul-musannifin',
    publisher_name: 'دار المصنفین شبلی اکیڈمی',
    source_hash: 'a'.repeat(64),
    volume_count: 2,
    page_count: 420,
    excerpt: 'نبی کریم ﷺ کی حیاتِ طیبہ کا مستند علمی مطالعہ۔',
  },
  {
    book_id: 'ar-fiqh-002',
    edition_id: 'ed-01',
    title: 'الهداية في شرح بداية المبتدي',
    language: 'ar',
    book_format: 'unicode',
    is_print_verified: false,
    print_parity_status: 'NOT_VERIFIED',
    author_name: 'برهان الدين المرغيناني',
    category_name: 'فقه حنفي',
    edition_label: 'الطبعة الثانية',
    publisher_id: 'pub-bushra',
    publisher_name: 'مكتبة البشرى',
    source_hash: null,
    volume_count: 4,
    page_count: 1120,
    excerpt: 'كتاب الطهارة وأحكام الوضوء والغسل.',
  },
  {
    book_id: 'ur-minimal-003',
    edition_id: 'ed-01',
    title: 'منتخب مضامین',
    language: 'ur',
    book_format: 'unicode',
    is_print_verified: false,
    author_name: null,
    category_name: null,
    edition_label: null,
    publisher_id: null,
    publisher_name: 'مکتبہ جدید',
    source_hash: null,
    volume_count: 1,
    page_count: 95,
    excerpt: 'اردو ادب اور تحقیق پر مضامین۔',
  },
];

test('CHOOSER_SEARCH_SCOPE_OPTIONS exposes title, title_author, and title_author_card modes', () => {
  assert.deepEqual(
    CHOOSER_SEARCH_SCOPE_OPTIONS.map((o) => o.value),
    ['title', 'title_author', 'title_author_card'],
  );
});

test('filterChooserBooks enforces title-only, title+author, and title+author+card scopes', () => {
  // Empty query returns all books
  assert.equal(filterChooserBooks(SAMPLE_BOOKS, '   ', 'title').length, 3);

  // Title-only matches title, ignores author/category/publisher/excerpt
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'سیرتِ طیبہ', 'title').map((b) => b.book_id),
    ['ur-seerah-001'],
  );
  assert.equal(filterChooserBooks(SAMPLE_BOOKS, 'شبلی نعمانی', 'title').length, 0);
  assert.equal(filterChooserBooks(SAMPLE_BOOKS, 'فقه حنفي', 'title').length, 0);

  // Title + Author matches author_name, still ignores category/publisher/excerpt
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'شبلی نعمانی', 'title_author').map((b) => b.book_id),
    ['ur-seerah-001'],
  );
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'المرغيناني', 'title_author').map((b) => b.book_id),
    ['ar-fiqh-002'],
  );
  // Must NOT substitute publisher_name for missing author_name
  assert.equal(filterChooserBooks(SAMPLE_BOOKS, 'مکتبہ جدید', 'title_author').length, 0);
  assert.equal(filterChooserBooks(SAMPLE_BOOKS, 'فقه حنفي', 'title_author').length, 0);

  // Title + Author + Card matches category, publisher, edition, and excerpt
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'فقه حنفي', 'title_author_card').map((b) => b.book_id),
    ['ar-fiqh-002'],
  );
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'مکتبہ جدید', 'title_author_card').map((b) => b.book_id),
    ['ur-minimal-003'],
  );
  assert.deepEqual(
    filterChooserBooks(SAMPLE_BOOKS, 'أحكام الوضوء', 'title_author_card').map((b) => b.book_id),
    ['ar-fiqh-002'],
  );
});

test('formatMetadataField returns trimmed text or em-dash without inventing metadata', () => {
  assert.equal(formatMetadataField('  مولانا شبلی نعمانی  '), 'مولانا شبلی نعمانی');
  assert.equal(formatMetadataField(null), '—');
  assert.equal(formatMetadataField(undefined), '—');
  assert.equal(formatMetadataField('   '), '—');
});

test('resolveBookVerificationBadge renders verified only when all authoritative AMD-02 conditions hold', () => {
  const attested = resolveBookVerificationBadge(SAMPLE_BOOKS[0], {
    manifestSignatureVerified: true,
  });
  assert.equal(attested.verified, true);
  assert.equal(attested.variant, 'verified');
  assert.equal(attested.labelUr, 'موافق للمطبوع');
  assert.deepEqual(attested.missingConditions, []);

  // Fail closed when manifestSignatureVerified is omitted or false
  const unsigned = resolveBookVerificationBadge(SAMPLE_BOOKS[0]);
  assert.equal(unsigned.verified, false);
  assert.equal(unsigned.variant, 'digital');
  assert.equal(unsigned.labelUr, 'ترقيم رقمي');
  assert.ok(unsigned.missingConditions.includes('manifest_signature'));

  // Fail closed when print_parity_status is null, missing, PARTIAL, MISMATCH, or NOT_VERIFIED
  const { print_parity_status: _omitted, ...withoutParityStatus } = SAMPLE_BOOKS[0];
  const nonVerifiedCases = [
    { label: 'null', book: { ...SAMPLE_BOOKS[0], print_parity_status: null } },
    { label: 'missing', book: withoutParityStatus },
    { label: 'PARTIAL', book: { ...SAMPLE_BOOKS[0], print_parity_status: 'PARTIAL' } },
    { label: 'MISMATCH', book: { ...SAMPLE_BOOKS[0], print_parity_status: 'MISMATCH' } },
    { label: 'NOT_VERIFIED', book: { ...SAMPLE_BOOKS[0], print_parity_status: 'NOT_VERIFIED' } },
  ];
  for (const tc of nonVerifiedCases) {
    const res = resolveBookVerificationBadge(tc.book, {
      manifestSignatureVerified: true,
    });
    assert.equal(res.verified, false, `${tc.label} must fail closed`);
    assert.equal(res.variant, 'digital', `${tc.label} must render digital variant`);
    assert.equal(res.labelUr, 'ترقيم رقمي', `${tc.label} must render digital label`);
    assert.ok(
      res.missingConditions.includes('print_parity_status'),
      `${tc.label} must report missing print_parity_status condition`,
    );
  }

  // Fail closed when source_hash, edition_label, or publisher_id is absent
  const noSourceHash = resolveBookVerificationBadge(
    { ...SAMPLE_BOOKS[0], source_hash: null },
    { manifestSignatureVerified: true },
  );
  assert.equal(noSourceHash.verified, false);
  assert.equal(noSourceHash.labelUr, 'ترقيم رقمي');
  assert.ok(noSourceHash.missingConditions.includes('source_hash'));

  // Fail closed when is_print_verified is false
  const unverified = resolveBookVerificationBadge(SAMPLE_BOOKS[1], {
    manifestSignatureVerified: true,
  });
  assert.equal(unverified.verified, false);
  assert.equal(unverified.labelUr, 'ترقيم رقمي');
});
