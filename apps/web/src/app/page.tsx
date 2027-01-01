'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useQuery } from '@tanstack/react-query';
import {
  BookOpen,
  Check,
  Copy,
  Info,
  LayoutGrid,
  List,
  ShieldCheck,
  Star,
} from 'lucide-react';
import { BookInfoDrawer } from '../components/BookInfoDrawer';
import { getCatalogBooks, type WebCatalogBookMetadata } from '../lib/api';
import { buildBookDeepLink, formatBookTypeLabel } from '../lib/reader';
import {
  makeBookShelfKey,
  readFavoriteKeys,
  readRecentReads,
  toggleFavoriteKey,
  type RecentReadEntry,
} from '../lib/readingShelf';
import {
  DEFAULT_LIBRARY_FILTERS,
  filterLibraryBooks,
  formatLanguageLabelUr,
  readStoredLibraryViewMode,
  writeStoredLibraryViewMode,
  type LibraryFilterState,
  type LibraryLanguageFilter,
  type LibraryViewMode,
} from '../lib/libraryFilters';
import { WebAuthSyncClient } from '../lib/webAuthSyncClient';
import {
  WebAccountSyncController,
  type WebAccountStateSnapshot,
} from '../lib/webAccountState';
import {
  getWebUiStrings,
  readStoredWebUiLang,
  writeStoredWebUiLang,
  type WebUiLang,
} from '../lib/webUiStrings';
import { WebAccountSyncPanel } from '../components/WebAccountSyncPanel';
import { AppShellHeader } from '../components/AppShellHeader';
import { AppButton, Badge, IconButton, SurfaceCard } from '../components/ui';

export default function HomePage() {
  const [selectedKey, setSelectedKey] = useState<string>('');
  const [infoBook, setInfoBook] = useState<WebCatalogBookMetadata | null>(null);
  const [copied, setCopied] = useState(false);
  const [accountOpen, setAccountOpen] = useState(false);
  const [uiLang, setUiLang] = useState<WebUiLang>('ur');
  const [viewMode, setViewMode] = useState<LibraryViewMode>('grid');
  const [shelfTab, setShelfTab] = useState<'all' | 'recent' | 'favorites'>('all');
  const [recentReads, setRecentReads] = useState<RecentReadEntry[]>([]);
  const [favoriteKeys, setFavoriteKeys] = useState<string[]>([]);
  const [filters, setFilters] = useState<LibraryFilterState>(
    DEFAULT_LIBRARY_FILTERS,
  );

  useEffect(() => {
    setUiLang(readStoredWebUiLang());
    setViewMode(readStoredLibraryViewMode(window.localStorage));
    setRecentReads(readRecentReads(window.localStorage));
    setFavoriteKeys(readFavoriteKeys(window.localStorage));
  }, []);

  const handleToggleFavorite = (bookId: string, editionId: string) => {
    const next = toggleFavoriteKey(bookId, editionId, window.localStorage);
    setFavoriteKeys(next);
  };

  const handleChangeUiLang = (next: WebUiLang) => {
    setUiLang(next);
    writeStoredWebUiLang(next);
  };

  const handleChangeViewMode = (next: LibraryViewMode) => {
    setViewMode(next);
    writeStoredLibraryViewMode(next, window.localStorage);
  };

  const accountController = useMemo(() => {
    let ctrlRef: WebAccountSyncController | null = null;
    const client = new WebAuthSyncClient({
      onDeviceRevoked: () => {
        ctrlRef?.handleDeviceRevoked();
      },
      onAccountDeleted: () => {
        ctrlRef?.handleAccountDeleted();
      },
    });
    const ctrl = new WebAccountSyncController(client);
    ctrlRef = ctrl;
    return ctrl;
  }, []);

  const [accountState, setAccountState] = useState<WebAccountStateSnapshot>(() =>
    accountController.getState(),
  );

  useEffect(() => {
    return accountController.subscribe(setAccountState);
  }, [accountController]);

  const uiStrings = getWebUiStrings(uiLang);

  // Single enriched request powers Home cards, table, and preview (avoids multi-request waterfall).
  const catalogBooksQuery = useQuery({
    queryKey: ['web-catalog-books'],
    queryFn: getCatalogBooks,
    retry: 1,
    staleTime: 60_000,
  });

  const allBooks: WebCatalogBookMetadata[] = catalogBooksQuery.data?.books ?? [];
  const favoriteSet = useMemo(() => new Set(favoriteKeys), [favoriteKeys]);
  const recentByKey = useMemo(() => {
    const map = new Map<string, RecentReadEntry>();
    for (const r of recentReads) {
      map.set(makeBookShelfKey(r.bookId, r.editionId), r);
    }
    return map;
  }, [recentReads]);

  const continueEntry = useMemo(() => {
    for (const r of recentReads) {
      const match = allBooks.find(
        (b) => b.book_id === r.bookId && b.edition_id === r.editionId,
      );
      if (match) return { book: match, recent: r };
    }
    return null;
  }, [recentReads, allBooks]);

  const shelfScopedBooks = useMemo(() => {
    if (shelfTab === 'favorites') {
      return allBooks.filter((b) =>
        favoriteSet.has(makeBookShelfKey(b.book_id, b.edition_id)),
      );
    }
    if (shelfTab === 'recent') {
      return recentReads
        .map((r) =>
          allBooks.find(
            (b) => b.book_id === r.bookId && b.edition_id === r.editionId,
          ),
        )
        .filter((b): b is WebCatalogBookMetadata => Boolean(b));
    }
    return allBooks;
  }, [allBooks, shelfTab, favoriteSet, recentReads]);

  const filteredBooks = useMemo(
    () => filterLibraryBooks(shelfScopedBooks, filters),
    [shelfScopedBooks, filters],
  );

  const urduCount = useMemo(
    () => allBooks.filter((b) => b.language === 'ur').length,
    [allBooks],
  );
  const arabicCount = useMemo(
    () => allBooks.filter((b) => b.language === 'ar').length,
    [allBooks],
  );

  const activeBook =
    filteredBooks.find((b) => `${b.book_id}::${b.edition_id}` === selectedKey) ??
    filteredBooks[0] ??
    null;

  const activeReaderHref = activeBook
    ? buildBookDeepLink(activeBook.book_id, 1, 1, activeBook.edition_id)
    : '/';

  const copyHawala = async () => {
    if (!activeBook) return;
    const publisherPart = activeBook.publisher_name
      ? ` (${activeBook.publisher_name})`
      : activeBook.edition_label
        ? ` (${activeBook.edition_label})`
        : '';
    const citation = `${activeBook.excerpt} — ${activeBook.title}${publisherPart} ج 1 ص 1`;
    try {
      await navigator.clipboard.writeText(citation);
    } catch {
      // Clipboard may be unavailable in non-secure/headless contexts.
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  };

  const accountButtonLabel =
    accountState.status === 'signed_in'
      ? uiStrings.accountButtonSignedIn
      : accountState.status === 'revoked'
        ? uiStrings.accountButtonRevoked
        : accountState.status === 'deleted'
          ? uiStrings.accountButtonDeleted
          : uiStrings.accountButtonGuest;

  const langOptions: Array<{ id: LibraryLanguageFilter; label: string }> = [
    { id: 'all', label: 'سب زبانیں' },
    { id: 'ur', label: 'اردو' },
    { id: 'ar', label: 'عربی' },
  ];

  return (
    <div style={{ height: '100vh', overflowY: 'auto', backgroundColor: 'var(--mk-bg)' }}>
      <AppShellHeader
        activeNav="library"
        accountLabel={accountButtonLabel}
        accountStatus={accountState.status}
        onOpenAccount={() => setAccountOpen(true)}
      />

      <main dir="rtl" className="mk-lib-main">
        <div className="mk-lib-top">
          <h1 className="mk-lib-heading">کتب خانہ</h1>
          {!catalogBooksQuery.isLoading && !catalogBooksQuery.isError && (
            <div className="mk-lib-stats">
              <Badge variant="neutral">کل کتب: {allBooks.length}</Badge>
              <Badge variant="neutral">اردو: {urduCount}</Badge>
              <Badge variant="neutral">عربی: {arabicCount}</Badge>
            </div>
          )}
        </div>

        {continueEntry && (
          <SurfaceCard
            variant="elevated"
            style={{
              padding: '14px 18px',
              display: 'flex',
              flexWrap: 'wrap',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 12,
              borderInlineStart: '4px solid var(--mk-accent)',
            }}
          >
            <div style={{ display: 'grid', gap: 2 }}>
              <span className="mk-book-card__meta">مطالعہ جاری رکھیں</span>
              <strong
                style={{
                  fontFamily:
                    continueEntry.book.language === 'ur'
                      ? 'var(--mk-font-urdu)'
                      : 'var(--mk-font-arabic-reading)',
                  fontSize: 19,
                  lineHeight: continueEntry.book.language === 'ur' ? 2 : 1.75,
                }}
              >
                {continueEntry.book.title}
              </strong>
              <span className="mk-book-card__meta">
                جلد {continueEntry.recent.volumeNo} · صفحہ {continueEntry.recent.pageNo}
              </span>
            </div>
            <Link
              href={buildBookDeepLink(
                continueEntry.recent.bookId,
                continueEntry.recent.volumeNo,
                continueEntry.recent.pageNo,
                continueEntry.recent.editionId,
              )}
              className="mk-btn mk-btn--primary mk-btn--sm"
            >
              <BookOpen size={14} />
              <span>مطالعہ جاری رکھیں</span>
            </Link>
          </SurfaceCard>
        )}

        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }} role="tablist" aria-label="کتب کے حصے">
          {(
            [
              { id: 'all', label: `تمام کتب (${allBooks.length})` },
              { id: 'recent', label: `حالیہ (${recentReads.length})` },
              { id: 'favorites', label: `پسندیدہ (${favoriteKeys.length})` },
            ] as const
          ).map((tab) => {
            const active = shelfTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                role="tab"
                aria-selected={active}
                onClick={() => setShelfTab(tab.id)}
                className={`mk-lib-chip mk-focusable${active ? ' mk-lib-chip--active' : ''}`}
              >
                {tab.label}
              </button>
            );
          })}
        </div>

        <div className="mk-lib-toolbar" role="region" aria-label="فہرست کے فلٹرز">
          <div className="mk-lib-filters">
            {langOptions.map((opt) => {
              const active = filters.language === opt.id;
              return (
                <button
                  key={opt.id}
                  type="button"
                  aria-pressed={active}
                  onClick={() =>
                    setFilters((prev) => ({ ...prev, language: opt.id }))
                  }
                  className={`mk-lib-chip mk-focusable${active ? ' mk-lib-chip--active' : ''}`}
                >
                  {opt.label}
                </button>
              );
            })}

            <select
              aria-label="کتاب کی نوعیت"
              value={filters.format}
              onChange={(e) =>
                setFilters((prev) => ({
                  ...prev,
                  format: e.target.value as LibraryFilterState['format'],
                }))
              }
              className="mk-shell-select"
            >
              <option value="all">تمام صورتیں</option>
              <option value="hybrid_pdf_unicode">متن + PDF</option>
              <option value="unicode">متن</option>
              <option value="pdf_only">صرف PDF</option>
              <option value="pdf_with_toc_index">PDF + فہرست</option>
            </select>

            <button
              type="button"
              aria-pressed={filters.verifiedOnly}
              onClick={() =>
                setFilters((prev) => ({
                  ...prev,
                  verifiedOnly: !prev.verifiedOnly,
                }))
              }
              className={`mk-lib-chip mk-focusable${filters.verifiedOnly ? ' mk-lib-chip--active' : ''}`}
            >
              <ShieldCheck size={13} aria-hidden="true" />
              <span>صرف موافق للمطبوع</span>
            </button>
          </div>

          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
            <IconButton
              ariaLabel="کارڈ منظر"
              tooltip="کارڈ منظر"
              active={viewMode === 'grid'}
              size="sm"
              onClick={() => handleChangeViewMode('grid')}
            >
              <LayoutGrid size={16} />
            </IconButton>
            <IconButton
              ariaLabel="جدول منظر"
              tooltip="جدول منظر"
              active={viewMode === 'table'}
              size="sm"
              onClick={() => handleChangeViewMode('table')}
            >
              <List size={16} />
            </IconButton>
          </div>
        </div>

        {catalogBooksQuery.isLoading && (
          <div className="mk-lib-grid" aria-label="فہرست لوڈ ہو رہی ہے">
            {[1, 2, 3].map((i) => (
              <SurfaceCard key={i} variant="elevated" className="mk-book-card">
                <div style={{ display: 'grid', gap: 10 }}>
                  <div className="mk-skeleton" style={{ height: 26, width: '78%' }} />
                  <div className="mk-skeleton" style={{ height: 14, width: '50%' }} />
                  <div className="mk-skeleton" style={{ height: 42, width: '100%' }} />
                </div>
                <div className="mk-skeleton" style={{ height: 32, width: '40%' }} />
              </SurfaceCard>
            ))}
          </div>
        )}

        {catalogBooksQuery.isError && (
          <SurfaceCard variant="flat" style={{ padding: 24, display: 'grid', gap: 12 }}>
            <p style={{ margin: 0, fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 14, color: 'var(--mk-danger)' }}>
              فہرست لوڈ نہ ہو سکی۔ براہِ کرم دوبارہ کوشش کریں۔
            </p>
            <div>
              <AppButton
                variant="secondary"
                size="sm"
                onClick={() => void catalogBooksQuery.refetch()}
              >
                دوبارہ کوشش کریں
              </AppButton>
            </div>
          </SurfaceCard>
        )}

        {!catalogBooksQuery.isLoading &&
          !catalogBooksQuery.isError &&
          filteredBooks.length === 0 && (
            <SurfaceCard variant="flat" style={{ padding: 24, display: 'grid', gap: 10 }}>
              <p style={{ margin: 0, fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 14 }}>
                {shelfTab === 'favorites'
                  ? 'ابھی کوئی کتاب پسندیدہ میں شامل نہیں کی گئی۔ کسی بھی کتاب پر ستارہ دبا کر شامل کریں۔'
                  : shelfTab === 'recent'
                    ? 'ابھی کوئی کتاب حال ہی میں نہیں کھولی گئی۔'
                    : 'منتخب فلٹرز کے مطابق کوئی کتاب دستیاب نہیں ہے۔'}
              </p>
              <div>
                <AppButton
                  variant="secondary"
                  size="sm"
                  onClick={() => {
                    setShelfTab('all');
                    setFilters(DEFAULT_LIBRARY_FILTERS);
                  }}
                >
                  تمام کتب دکھائیں
                </AppButton>
              </div>
            </SurfaceCard>
          )}

        {!catalogBooksQuery.isLoading &&
          !catalogBooksQuery.isError &&
          filteredBooks.length > 0 &&
          viewMode === 'grid' && (
            <div className="mk-lib-grid">
              {filteredBooks.map((book) => {
                const key = `${book.book_id}::${book.edition_id}`;
                const selected = activeBook
                  ? key === `${activeBook.book_id}::${activeBook.edition_id}`
                  : false;
                const isUrdu = book.language === 'ur';
                const isFav = favoriteSet.has(key);
                const lastPos = recentByKey.get(key);
                const href = buildBookDeepLink(
                  book.book_id,
                  lastPos?.volumeNo ?? 1,
                  lastPos?.pageNo ?? 1,
                  book.edition_id,
                );
                return (
                  <SurfaceCard
                    key={key}
                    variant="elevated"
                    interactive
                    selected={selected}
                    className="mk-book-card"
                    onClick={() => setSelectedKey(key)}
                  >
                    <div style={{ display: 'grid', gap: 8 }}>
                      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                        <Badge variant="neutral">
                          {formatLanguageLabelUr(book.language)}
                        </Badge>
                        <Badge variant="neutral">
                          {formatBookTypeLabel(book.book_format)}
                        </Badge>
                        <Badge variant="digital">ترقيم رقمي</Badge>
                      </div>

                      <h2
                        className={`mk-book-card__title ${
                          isUrdu
                            ? 'mk-book-card__title--ur'
                            : 'mk-book-card__title--ar'
                        }`}
                      >
                        {book.title}
                      </h2>

                      <div className="mk-book-card__meta">
                        {book.publisher_name ?? book.edition_label ?? ''}
                        {book.page_count != null
                          ? `${book.publisher_name || book.edition_label ? ' · ' : ''}${book.page_count} صفحات`
                          : ''}
                      </div>

                      {book.excerpt && (
                        <p
                          className={`mk-book-card__excerpt ${
                            isUrdu
                              ? 'mk-book-card__excerpt--ur'
                              : 'mk-book-card__excerpt--ar'
                          }`}
                        >
                          {book.excerpt}
                        </p>
                      )}
                    </div>

                    <div className="mk-book-card__footer">
                      <span className="mk-book-card__meta">
                        {lastPos
                          ? `صفحہ ${lastPos.pageNo}`
                          : `جلد ${book.volume_count}`}
                      </span>
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                        <IconButton
                          ariaLabel="کتاب کا تعارف"
                          tooltip="کتاب کا تعارف"
                          size="sm"
                          onClick={(e) => {
                            e.stopPropagation();
                            setInfoBook(book);
                          }}
                        >
                          <Info size={14} />
                        </IconButton>
                        <IconButton
                          ariaLabel={isFav ? 'پسندیدہ سے ہٹائیں' : 'پسندیدہ میں شامل کریں'}
                          tooltip={isFav ? 'پسندیدہ سے ہٹائیں' : 'پسندیدہ میں شامل کریں'}
                          active={isFav}
                          size="sm"
                          onClick={(e) => {
                            e.stopPropagation();
                            handleToggleFavorite(book.book_id, book.edition_id);
                          }}
                        >
                          <Star size={14} fill={isFav ? 'currentColor' : 'none'} />
                        </IconButton>
                        <Link
                          href={href}
                          onClick={(e) => e.stopPropagation()}
                          className="mk-btn mk-btn--primary mk-btn--sm"
                        >
                          <BookOpen size={14} />
                          <span>{lastPos ? 'جاری رکھیں' : 'مطالعہ'}</span>
                        </Link>
                      </div>
                    </div>
                  </SurfaceCard>
                );
              })}
            </div>
          )}

        {!catalogBooksQuery.isLoading &&
          !catalogBooksQuery.isError &&
          filteredBooks.length > 0 &&
          viewMode === 'table' && (
            <div className="mk-lib-table-wrap">
              <table className="mk-lib-table">
                <thead>
                  <tr>
                    <th>کتاب</th>
                    <th>زبان</th>
                    <th>صورت</th>
                    <th>تعدادِ صفحات</th>
                    <th>ترقیم</th>
                    <th>کارروائی</th>
                  </tr>
                </thead>
                <tbody>
                  {filteredBooks.map((book) => {
                    const key = `${book.book_id}::${book.edition_id}`;
                    const selected = activeBook
                      ? key === `${activeBook.book_id}::${activeBook.edition_id}`
                      : false;
                    const isUrdu = book.language === 'ur';
                    const href = buildBookDeepLink(
                      book.book_id,
                      1,
                      1,
                      book.edition_id,
                    );
                    return (
                      <tr
                        key={key}
                        className={`mk-lib-row${selected ? ' mk-lib-row--selected' : ''}`}
                        onClick={() => setSelectedKey(key)}
                      >
                        <td
                          style={{
                            fontFamily: isUrdu
                              ? 'var(--mk-font-urdu)'
                              : 'var(--mk-font-arabic-reading)',
                            fontSize: 17,
                            lineHeight: isUrdu ? 2 : 1.75,
                          }}
                        >
                          {book.title}
                        </td>
                        <td>
                          <Badge variant="neutral">
                            {formatLanguageLabelUr(book.language)}
                          </Badge>
                        </td>
                        <td>{formatBookTypeLabel(book.book_format)}</td>
                        <td>{book.page_count ?? '—'}</td>
                        <td>
                          <Badge variant="digital">ترقيم رقمي</Badge>
                        </td>
                        <td>
                          <Link
                            href={href}
                            onClick={(e) => e.stopPropagation()}
                            className="mk-btn mk-btn--primary mk-btn--sm"
                          >
                            مطالعہ
                          </Link>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}

        {activeBook && (
          <SurfaceCard variant="paper" className="mk-lib-preview">
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 12,
              }}
            >
              <div style={{ display: 'grid', gap: 4 }}>
                <strong
                  style={{
                    fontFamily:
                      activeBook.language === 'ur'
                        ? 'var(--mk-font-urdu)'
                        : 'var(--mk-font-arabic-reading)',
                    fontSize: 21,
                    lineHeight: activeBook.language === 'ur' ? 2 : 1.75,
                  }}
                >
                  {activeBook.title}
                </strong>
                <span className="mk-book-card__meta">
                  {activeBook.publisher_name ?? activeBook.edition_label ?? ''}
                  {activeBook.publisher_name || activeBook.edition_label
                    ? ' · '
                    : ''}
                  ترقيم رقمي
                  {activeBook.page_count != null
                    ? ` · ${activeBook.page_count} صفحات`
                    : ''}
                </span>
              </div>

              <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
                <Link href={activeReaderHref} className="mk-btn mk-btn--primary mk-btn--sm">
                  <BookOpen size={14} />
                  <span>مطالعہ کھولیں</span>
                </Link>
                <AppButton variant="secondary" size="sm" onClick={() => setInfoBook(activeBook)}>
                  <Info size={14} />
                  <span>تعارف</span>
                </AppButton>
                <AppButton variant="secondary" size="sm" onClick={copyHawala}>
                  {copied ? <Check size={14} /> : <Copy size={14} />}
                  <span>{copied ? 'کاپی ہو گیا' : 'حوالہ'}</span>
                </AppButton>
              </div>
            </div>

            {activeBook.excerpt && (
              <p
                style={{
                  margin: 0,
                  fontFamily:
                    activeBook.language === 'ur'
                      ? 'var(--mk-font-urdu)'
                      : 'var(--mk-font-arabic-reading)',
                  fontSize: 20,
                  lineHeight: activeBook.language === 'ur' ? 2.1 : 1.85,
                }}
              >
                {activeBook.excerpt}
              </p>
            )}
          </SurfaceCard>
        )}
      </main>

      <WebAccountSyncPanel
        open={accountOpen}
        onClose={() => setAccountOpen(false)}
        controller={accountController}
        state={accountState}
        lang={uiLang}
        onChangeLang={handleChangeUiLang}
      />

      <BookInfoDrawer
        book={infoBook}
        open={Boolean(infoBook)}
        onClose={() => setInfoBook(null)}
      />
    </div>
  );
}
