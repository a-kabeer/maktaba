'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useQuery } from '@tanstack/react-query';
import {
  AlertCircle,
  ArrowRight,
  BookOpen,
  Check,
  Copy,
  Globe,
  RefreshCw,
  Search,
  ShieldCheck,
  X,
} from 'lucide-react';
import { getCatalogBooks, getVerifiedCatalogManifest } from '../lib/api';
import {
  WEB_THEMES,
  formatWebHawalaCitation,
  type WebThemeName,
} from '../lib/reader';
import {
  WEB_SEARCH_LIMIT_OPTIONS,
  WebSearchError,
  buildSearchHitDeepLink,
  buildWebSearchRouteUrl,
  executeWebSearch,
  getWebSearchStrings,
  isLikelyUrduText,
  splitSnippetWithHighlights,
  type WebSearchHit,
  type WebSearchMode,
} from '../lib/webSearch';
import {
  readStoredWebUiLang,
  writeStoredWebUiLang,
  type WebUiLang,
} from '../lib/webUiStrings';

export interface WebSearchClientProps {
  initialQuery?: string;
  initialMode?: WebSearchMode;
  initialLimit?: number;
  initialPrintVerifiedOnly?: boolean;
}

const EXAMPLE_QUERIES = ['النيات', 'علم اور کتاب', 'تحقیق'] as const;

export function WebSearchClient({
  initialQuery = '',
  initialMode = 'exact',
  initialLimit = 20,
  initialPrintVerifiedOnly = false,
}: WebSearchClientProps) {
  const router = useRouter();
  const [uiLang, setUiLang] = useState<WebUiLang>('ur');

  useEffect(() => {
    setUiLang(readStoredWebUiLang());
  }, []);

  const handleChangeUiLang = (next: WebUiLang) => {
    setUiLang(next);
    writeStoredWebUiLang(next);
  };
  const [theme, setTheme] = useState<WebThemeName>('light');
  const [draftQuery, setDraftQuery] = useState(initialQuery);
  const [submittedQuery, setSubmittedQuery] = useState(initialQuery.trim());
  const [mode, setMode] = useState<WebSearchMode>(initialMode);
  const [limit, setLimit] = useState<number>(initialLimit);
  const [printVerifiedOnly, setPrintVerifiedOnly] = useState<boolean>(
    initialPrintVerifiedOnly,
  );
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', theme);
  }, [theme]);

  const t = getWebSearchStrings(uiLang);

  const catalog = useQuery({
    queryKey: ['web-verified-catalog'],
    queryFn: getVerifiedCatalogManifest,
    retry: 1,
  });

  const catalogBooksMeta = useQuery({
    queryKey: ['web-catalog-books'],
    queryFn: getCatalogBooks,
    retry: 1,
  });

  const bookTitleByKey = useMemo(() => {
    const map = new Map<string, string>();
    for (const b of catalogBooksMeta.data?.books ?? []) {
      map.set(`${b.book_id}::${b.edition_id}`, b.title);
      if (!map.has(b.book_id)) {
        map.set(b.book_id, b.title);
      }
    }
    return map;
  }, [catalogBooksMeta.data]);

  const bookFormatByKey = useMemo(() => {
    const map = new Map<string, string>();
    for (const b of catalog.data?.manifest.books ?? []) {
      map.set(`${b.book_id}::${b.edition_id}`, b.book_format);
      if (!map.has(b.book_id)) {
        map.set(b.book_id, b.book_format);
      }
    }
    return map;
  }, [catalog.data]);

  const searchQuery = useQuery({
    queryKey: [
      'web-online-search',
      submittedQuery,
      mode,
      limit,
      printVerifiedOnly,
    ],
    queryFn: ({ signal }) =>
      executeWebSearch(
        {
          query: submittedQuery,
          mode,
          limit,
          isPrintVerifiedOnly: printVerifiedOnly,
        },
        { signal },
      ),
    enabled: submittedQuery.length > 0,
    retry: false,
  });

  const syncRoute = (next: {
    query: string;
    mode: WebSearchMode;
    limit: number;
    isPrintVerifiedOnly: boolean;
  }) => {
    router.replace(buildWebSearchRouteUrl(next));
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const trimmed = draftQuery.trim();
    setSubmittedQuery(trimmed);
    syncRoute({
      query: trimmed,
      mode,
      limit,
      isPrintVerifiedOnly: printVerifiedOnly,
    });
  };

  const handleClear = () => {
    setDraftQuery('');
    setSubmittedQuery('');
    syncRoute({
      query: '',
      mode,
      limit,
      isPrintVerifiedOnly: printVerifiedOnly,
    });
  };

  const handleModeChange = (nextMode: WebSearchMode) => {
    setMode(nextMode);
    if (submittedQuery) {
      syncRoute({
        query: submittedQuery,
        mode: nextMode,
        limit,
        isPrintVerifiedOnly: printVerifiedOnly,
      });
    }
  };

  const handleLimitChange = (nextLimit: number) => {
    setLimit(nextLimit);
    if (submittedQuery) {
      syncRoute({
        query: submittedQuery,
        mode,
        limit: nextLimit,
        isPrintVerifiedOnly: printVerifiedOnly,
      });
    }
  };

  const handleVerifiedToggle = (checked: boolean) => {
    setPrintVerifiedOnly(checked);
    if (submittedQuery) {
      syncRoute({
        query: submittedQuery,
        mode,
        limit,
        isPrintVerifiedOnly: checked,
      });
    }
  };

  const handleExampleClick = (example: string) => {
    setDraftQuery(example);
    setSubmittedQuery(example);
    syncRoute({
      query: example,
      mode,
      limit,
      isPrintVerifiedOnly: printVerifiedOnly,
    });
  };

  const handleCopyCitation = async (hit: WebSearchHit) => {
    const deepLinkPath = buildSearchHitDeepLink(hit);
    const shareUrl =
      typeof window !== 'undefined'
        ? `${window.location.origin}${deepLinkPath}`
        : deepLinkPath;
    const rawFormat =
      bookFormatByKey.get(`${hit.book_id}::${hit.edition_id}`) ??
      bookFormatByKey.get(hit.book_id) ??
      'unicode';
    const bookFormat =
      rawFormat === 'pdf_only' ||
      rawFormat === 'hybrid_pdf_unicode' ||
      rawFormat === 'pdf_with_toc_index'
        ? rawFormat
        : 'unicode';

    const citation = formatWebHawalaCitation({
      quoteText: hit.snippet,
      bookTitle:
        bookTitleByKey.get(`${hit.book_id}::${hit.edition_id}`) ??
        bookTitleByKey.get(hit.book_id) ??
        hit.book_id,
      bookFormat,
      volumeNo: hit.volume_no ?? 1,
      printedPageNo: hit.printed_page_no ?? 1,
      isPrintVerified: hit.is_print_verified,
      deepLinkUrl: shareUrl,
    });
    try {
      await navigator.clipboard.writeText(citation);
    } catch {
      // Clipboard may be unavailable in non-secure or headless contexts.
    }
    const key = `${hit.book_id}:${hit.passage_id}`;
    setCopiedKey(key);
    setTimeout(() => {
      setCopiedKey((prev) => (prev === key ? null : prev));
    }, 1800);
  };

  const isUnavailableError =
    searchQuery.error instanceof WebSearchError &&
    searchQuery.error.code === 'INDEX_UNAVAILABLE';

  const hits = searchQuery.data?.hits ?? [];
  const totalHits = searchQuery.data?.total_hits ?? 0;

  return (
    <div
      dir={t.dir}
      style={{
        height: '100vh',
        overflowY: 'auto',
        backgroundColor: 'var(--mk-bg)',
        color: 'var(--mk-text-primary)',
        fontFamily: t.uiFont,
      }}
    >
      <header
        style={{
          position: 'sticky',
          top: 0,
          zIndex: 10,
          backgroundColor: 'var(--mk-surface)',
          borderBottom: '1px solid var(--mk-footnote-bg)',
          padding: '12px 20px',
          display: 'flex',
          flexWrap: 'wrap',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 12,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
          <Link
            href="/"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 10px',
              borderRadius: 8,
              backgroundColor: 'var(--mk-footnote-bg)',
              color: 'var(--mk-text-primary)',
              textDecoration: 'none',
              fontSize: 13,
            }}
          >
            <ArrowRight size={15} />
            <span>{t.backToLibrary}</span>
          </Link>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Search size={18} color="var(--mk-accent)" />
            <h1 style={{ margin: 0, fontSize: 19 }}>{t.pageTitle}</h1>
          </div>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <label style={{ display: 'inline-flex', alignItems: 'center', gap: 4, fontSize: 12 }}>
            <Globe size={14} color="var(--mk-text-secondary)" />
            <select
              aria-label="Language"
              value={uiLang}
              onChange={(e) => handleChangeUiLang(e.target.value as WebUiLang)}
              style={{
                padding: '6px 8px',
                borderRadius: 6,
                border: '1px solid var(--mk-footnote-bg)',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                fontFamily: t.uiFont,
                fontSize: 12,
              }}
            >
              <option value="ur">اردو</option>
              <option value="ar">العربية</option>
              <option value="en">English</option>
            </select>
          </label>

          <select
            aria-label="تھیم"
            value={theme}
            onChange={(e) => setTheme(e.target.value as WebThemeName)}
            style={{
              padding: '6px 10px',
              borderRadius: 6,
              border: '1px solid var(--mk-footnote-bg)',
              backgroundColor: 'var(--mk-footnote-bg)',
              color: 'var(--mk-text-primary)',
              fontFamily: t.uiFont,
              fontSize: 12,
            }}
          >
            {WEB_THEMES.map((option) => (
              <option key={option.id} value={option.id}>
                {option.labelUr}
              </option>
            ))}
          </select>
        </div>
      </header>

      <main style={{ maxWidth: 960, margin: '0 auto', padding: '24px 20px 56px', display: 'grid', gap: 20 }}>
        <section
          style={{
            padding: 20,
            borderRadius: 12,
            backgroundColor: 'var(--mk-surface)',
            display: 'grid',
            gap: 14,
          }}
        >
          <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)' }}>
            {t.pageSubtitle}
          </p>

          <form onSubmit={handleSubmit} style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            <div
              style={{
                flex: '1 1 280px',
                display: 'flex',
                alignItems: 'center',
                gap: 8,
                padding: '8px 12px',
                borderRadius: 8,
                backgroundColor: 'var(--mk-bg)',
                border: '1px solid var(--mk-footnote-bg)',
              }}
            >
              <Search size={16} color="var(--mk-text-secondary)" />
              <input
                type="search"
                value={draftQuery}
                onChange={(e) => setDraftQuery(e.target.value)}
                placeholder={t.searchInputPlaceholder}
                aria-label={t.pageTitle}
                style={{
                  flex: 1,
                  border: 'none',
                  outline: 'none',
                  backgroundColor: 'transparent',
                  color: 'var(--mk-text-primary)',
                  fontFamily: t.uiFont,
                  fontSize: 15,
                }}
              />
              {draftQuery && (
                <button
                  type="button"
                  onClick={handleClear}
                  aria-label={t.clearButton}
                  style={{
                    border: 'none',
                    background: 'transparent',
                    color: 'var(--mk-text-secondary)',
                    cursor: 'pointer',
                    padding: 4,
                    display: 'inline-flex',
                  }}
                >
                  <X size={15} />
                </button>
              )}
            </div>

            <button
              type="submit"
              disabled={!draftQuery.trim()}
              style={{
                padding: '10px 18px',
                borderRadius: 8,
                border: 'none',
                backgroundColor: 'var(--mk-accent)',
                color: '#FFFFFF',
                cursor: draftQuery.trim() ? 'pointer' : 'not-allowed',
                opacity: draftQuery.trim() ? 1 : 0.6,
                fontFamily: t.uiFont,
                fontSize: 14,
                fontWeight: 600,
              }}
            >
              {t.searchButton}
            </button>
          </form>

          <div
            style={{
              display: 'flex',
              flexWrap: 'wrap',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 12,
              paddingTop: 6,
              borderTop: '1px solid var(--mk-footnote-bg)',
            }}
          >
            <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8 }}>
              <span style={{ fontSize: 12, color: 'var(--mk-text-secondary)' }}>
                {t.modeLabel}:
              </span>
              {(
                [
                  { id: 'exact', label: t.modeExactLabel, hint: t.modeExactHint },
                  { id: 'broad', label: t.modeBroadLabel, hint: t.modeBroadHint },
                ] as const
              ).map((option) => {
                const active = mode === option.id;
                return (
                  <button
                    key={option.id}
                    type="button"
                    title={option.hint}
                    onClick={() => handleModeChange(option.id)}
                    style={{
                      padding: '6px 12px',
                      borderRadius: 6,
                      border: active
                        ? '1px solid var(--mk-accent)'
                        : '1px solid var(--mk-footnote-bg)',
                      backgroundColor: active
                        ? 'var(--mk-accent)'
                        : 'var(--mk-footnote-bg)',
                      color: active ? '#FFFFFF' : 'var(--mk-text-primary)',
                      cursor: 'pointer',
                      fontFamily: t.uiFont,
                      fontSize: 12,
                      fontWeight: active ? 600 : 400,
                    }}
                  >
                    {option.label}
                  </button>
                );
              })}
            </div>

            <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 14 }}>
              <label
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  fontSize: 12,
                  cursor: 'pointer',
                }}
              >
                <input
                  type="checkbox"
                  checked={printVerifiedOnly}
                  onChange={(e) => handleVerifiedToggle(e.target.checked)}
                />
                <span>{t.verifiedOnlyLabel}</span>
              </label>

              <label
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  fontSize: 12,
                  color: 'var(--mk-text-secondary)',
                }}
              >
                <span>{t.limitLabel}:</span>
                <select
                  value={limit}
                  onChange={(e) => handleLimitChange(Number.parseInt(e.target.value, 10))}
                  style={{
                    padding: '4px 8px',
                    borderRadius: 6,
                    border: '1px solid var(--mk-footnote-bg)',
                    backgroundColor: 'var(--mk-footnote-bg)',
                    color: 'var(--mk-text-primary)',
                    fontFamily: t.uiFont,
                    fontSize: 12,
                  }}
                >
                  {WEB_SEARCH_LIMIT_OPTIONS.map((opt) => (
                    <option key={opt} value={opt}>
                      {opt}
                    </option>
                  ))}
                </select>
              </label>
            </div>
          </div>

          <div style={{ fontSize: 12, color: 'var(--mk-text-secondary)' }}>
            {mode === 'exact' ? t.modeExactHint : t.modeBroadHint}
          </div>
        </section>

        {!submittedQuery && (
          <section
            style={{
              padding: 24,
              borderRadius: 12,
              backgroundColor: 'var(--mk-surface)',
              display: 'grid',
              gap: 12,
            }}
          >
            <h2 style={{ margin: 0, fontSize: 16 }}>{t.idleTitle}</h2>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
              {t.idleBody}
            </p>
            <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8 }}>
              <span style={{ fontSize: 12, color: 'var(--mk-text-secondary)' }}>
                {t.examplesLabel}
              </span>
              {EXAMPLE_QUERIES.map((example) => (
                <button
                  key={example}
                  type="button"
                  onClick={() => handleExampleClick(example)}
                  style={{
                    padding: '6px 12px',
                    borderRadius: 20,
                    border: '1px solid var(--mk-footnote-bg)',
                    backgroundColor: 'var(--mk-footnote-bg)',
                    color: 'var(--mk-text-primary)',
                    cursor: 'pointer',
                    fontFamily: isLikelyUrduText(example)
                      ? 'var(--mk-font-urdu)'
                      : 'var(--mk-font-arabic-reading)',
                    fontSize: 15,
                  }}
                >
                  {example}
                </button>
              ))}
            </div>
          </section>
        )}

        {submittedQuery && searchQuery.isLoading && (
          <section
            style={{
              padding: 24,
              borderRadius: 12,
              backgroundColor: 'var(--mk-surface)',
              fontSize: 14,
            }}
          >
            {t.loadingLabel}
          </section>
        )}

        {submittedQuery && searchQuery.isError && (
          <section
            role="alert"
            style={{
              padding: 20,
              borderRadius: 12,
              backgroundColor: 'var(--mk-surface)',
              border: '1px solid rgba(198, 40, 40, 0.35)',
              display: 'grid',
              gap: 10,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, color: '#c62828' }}>
              <AlertCircle size={18} />
              <strong>
                {isUnavailableError ? t.errorUnavailableTitle : t.errorGenericTitle}
              </strong>
            </div>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
              {isUnavailableError ? t.errorUnavailableBody : t.errorGenericBody}
            </p>
            <div>
              <button
                type="button"
                onClick={() => void searchQuery.refetch()}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '8px 14px',
                  borderRadius: 8,
                  border: '1px solid var(--mk-accent)',
                  backgroundColor: 'var(--mk-footnote-bg)',
                  color: 'var(--mk-accent)',
                  cursor: 'pointer',
                  fontFamily: t.uiFont,
                  fontSize: 13,
                  fontWeight: 600,
                }}
              >
                <RefreshCw size={14} />
                <span>{t.retryButton}</span>
              </button>
            </div>
          </section>
        )}

        {submittedQuery && searchQuery.isSuccess && hits.length === 0 && (
          <section
            style={{
              padding: 24,
              borderRadius: 12,
              backgroundColor: 'var(--mk-surface)',
              display: 'grid',
              gap: 8,
            }}
          >
            <h2 style={{ margin: 0, fontSize: 16 }}>{t.emptyTitle}</h2>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
              {t.emptyBody}
            </p>
            {printVerifiedOnly && (
              <p style={{ margin: 0, fontSize: 12, color: 'var(--mk-text-secondary)', lineHeight: 1.6 }}>
                {t.emptyVerifiedHint}
              </p>
            )}
          </section>
        )}

        {submittedQuery && searchQuery.isSuccess && hits.length > 0 && (
          <section style={{ display: 'grid', gap: 14 }}>
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 8,
                fontSize: 13,
                color: 'var(--mk-text-secondary)',
              }}
            >
              <span>
                {t.totalHitsPrefix} <strong>{totalHits}</strong> · {t.showingLabel}{' '}
                <strong>{hits.length}</strong>
              </span>
              <span>
                {searchQuery.data.mode === 'broad'
                  ? t.modeBroadLabel
                  : t.modeExactLabel}
              </span>
            </div>

            <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 12 }}>
              {hits.map((hit) => {
                const hitKey = `${hit.book_id}:${hit.passage_id}`;
                const bookTitle =
                  bookTitleByKey.get(`${hit.book_id}::${hit.edition_id}`) ??
                  bookTitleByKey.get(hit.book_id) ??
                  hit.book_id;
                const urduSnippet = isLikelyUrduText(hit.snippet);
                const segments = splitSnippetWithHighlights(
                  hit.snippet,
                  hit.mark_offsets,
                  submittedQuery,
                );
                const readerHref = buildSearchHitDeepLink(hit);
                const isCopied = copiedKey === hitKey;

                return (
                  <li
                    key={hitKey}
                    style={{
                      padding: 18,
                      borderRadius: 12,
                      backgroundColor: 'var(--mk-surface)',
                      display: 'grid',
                      gap: 12,
                    }}
                  >
                    <div
                      style={{
                        display: 'flex',
                        flexWrap: 'wrap',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 10,
                      }}
                    >
                      <div style={{ display: 'grid', gap: 4 }}>
                        <strong
                          style={{
                            fontFamily: isLikelyUrduText(bookTitle)
                              ? 'var(--mk-font-urdu)'
                              : 'var(--mk-font-arabic-reading)',
                            fontSize: 18,
                          }}
                        >
                          {bookTitle}
                        </strong>
                        <div
                          style={{
                            display: 'flex',
                            flexWrap: 'wrap',
                            alignItems: 'center',
                            gap: 8,
                            fontSize: 12,
                            color: 'var(--mk-text-secondary)',
                          }}
                        >
                          <span>
                            {t.volumePrefix} {hit.volume_no ?? 1} · {t.pagePrefix}{' '}
                            {hit.printed_page_no ?? 1}
                          </span>
                          <span>·</span>
                          <span
                            style={{
                              display: 'inline-flex',
                              alignItems: 'center',
                              gap: 4,
                              color: hit.is_print_verified
                                ? 'var(--mk-accent)'
                                : 'var(--mk-text-secondary)',
                              fontWeight: hit.is_print_verified ? 600 : 400,
                            }}
                          >
                            <ShieldCheck size={13} />
                            {hit.is_print_verified ? t.badgeVerified : t.badgeDigital}
                          </span>
                        </div>
                      </div>

                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
                        <Link
                          href={readerHref}
                          style={{
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: 6,
                            padding: '6px 12px',
                            borderRadius: 6,
                            backgroundColor: 'var(--mk-accent)',
                            color: '#FFFFFF',
                            textDecoration: 'none',
                            fontSize: 12,
                            fontWeight: 600,
                          }}
                        >
                          <BookOpen size={14} />
                          <span>{t.openReaderButton}</span>
                        </Link>
                        <button
                          type="button"
                          onClick={() => void handleCopyCitation(hit)}
                          style={{
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: 6,
                            padding: '6px 12px',
                            borderRadius: 6,
                            border: '1px solid var(--mk-accent)',
                            backgroundColor: 'var(--mk-footnote-bg)',
                            color: 'var(--mk-text-primary)',
                            cursor: 'pointer',
                            fontFamily: t.uiFont,
                            fontSize: 12,
                          }}
                        >
                          {isCopied ? <Check size={14} /> : <Copy size={14} />}
                          <span>
                            {isCopied ? t.copiedCitationButton : t.copyCitationButton}
                          </span>
                        </button>
                      </div>
                    </div>

                    <p
                      dir="rtl"
                      style={{
                        margin: 0,
                        fontFamily: urduSnippet
                          ? 'var(--mk-font-urdu)'
                          : 'var(--mk-font-arabic-reading)',
                        fontSize: urduSnippet ? 21 : 20,
                        lineHeight: urduSnippet ? 2.1 : 1.85,
                      }}
                    >
                      {segments.map((seg, idx) =>
                        seg.highlighted ? (
                          <mark
                            key={idx}
                            style={{
                              backgroundColor: 'var(--mk-hl-yellow)',
                              color: 'inherit',
                              padding: '0 3px',
                              borderRadius: 3,
                            }}
                          >
                            {seg.text}
                          </mark>
                        ) : (
                          <React.Fragment key={idx}>{seg.text}</React.Fragment>
                        ),
                      )}
                    </p>
                  </li>
                );
              })}
            </ul>
          </section>
        )}
      </main>
    </div>
  );
}
