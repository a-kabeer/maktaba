'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowRight,
  BookOpen,
  Check,
  ChevronLeft,
  ChevronRight,
  Copy,
  FileText,
  Link2,
  List,
  Search,
  ShieldCheck,
} from 'lucide-react';
import {
  WEB_API_BASE_URL,
  getBookDetail,
  getBookPassages,
  getVerifiedCatalogManifest,
} from '../lib/api';
import { evaluateAmd02PrintVerification } from '../lib/amd02';
import {
  WEB_THEMES,
  buildBookDeepLink,
  formatBookTypeLabel,
  formatWebHawalaCitation,
  resolvePdfPageFromMappings,
  resolveWebReaderControls,
  stripHarakatForDisplay,
  type WebBookFormat,
  type WebReaderMode,
  type WebThemeName,
} from '../lib/reader';

export interface WebReaderClientProps {
  bookId: string;
  volumeNo: number;
  pageNo: number;
  initialEditionId?: string;
}

export function WebReaderClient({
  bookId,
  volumeNo,
  pageNo,
  initialEditionId,
}: WebReaderClientProps) {
  const router = useRouter();
  const [theme, setTheme] = useState<WebThemeName>('light');
  const [hideHarakat, setHideHarakat] = useState(false);
  const [activeMode, setActiveMode] = useState<WebReaderMode>('unicode');
  const [showToc, setShowToc] = useState(false);
  const [showFootnotes, setShowFootnotes] = useState(true);
  const [selectedPassageId, setSelectedPassageId] = useState<string | null>(null);
  const [copiedCitation, setCopiedCitation] = useState(false);
  const [copiedLink, setCopiedLink] = useState(false);

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', theme);
  }, [theme]);

  const catalog = useQuery({
    queryKey: ['web-verified-catalog'],
    queryFn: getVerifiedCatalogManifest,
    retry: 1,
  });

  const catalogEntry = useMemo(() => {
    const books = catalog.data?.manifest.books ?? [];
    if (initialEditionId) {
      return (
        books.find(
          (b) => b.book_id === bookId && b.edition_id === initialEditionId,
        ) ?? books.find((b) => b.book_id === bookId)
      );
    }
    return books.find((b) => b.book_id === bookId);
  }, [catalog.data, bookId, initialEditionId]);

  const resolvedEditionId = initialEditionId ?? catalogEntry?.edition_id ?? '';
  const manifestSignatureVerified = Boolean(
    catalog.data?.manifestSignatureVerified,
  );

  const bookDetail = useQuery({
    queryKey: ['web-book-detail', bookId, resolvedEditionId],
    queryFn: () => getBookDetail(bookId, resolvedEditionId),
    enabled: Boolean(resolvedEditionId),
    retry: 1,
  });

  const bookFormat: WebBookFormat = bookDetail.data?.book_format ?? 'unicode';
  const isPdfOnlyFormat =
    bookFormat === 'pdf_only' || bookFormat === 'pdf_with_toc_index';

  useEffect(() => {
    if (isPdfOnlyFormat) {
      setActiveMode('pdf');
    } else if (bookFormat === 'unicode') {
      setActiveMode('unicode');
    }
  }, [bookFormat, isPdfOnlyFormat]);

  const passagesQuery = useQuery({
    queryKey: [
      'web-book-passages',
      bookId,
      resolvedEditionId,
      volumeNo,
      pageNo,
      isPdfOnlyFormat,
    ],
    queryFn: async () => {
      const primary = await getBookPassages(bookId, resolvedEditionId, {
        volumeNo: isPdfOnlyFormat ? undefined : volumeNo,
        printedPageNo: isPdfOnlyFormat ? undefined : pageNo,
        pdfPageNo: isPdfOnlyFormat ? pageNo : undefined,
        limit: 25,
      });
      if (!isPdfOnlyFormat && primary.passages.length === 0) {
        return getBookPassages(bookId, resolvedEditionId, {
          volumeNo,
          pdfPageNo: pageNo,
          limit: 25,
        });
      }
      return primary;
    },
    enabled: Boolean(resolvedEditionId && bookDetail.data),
    retry: 1,
  });

  const attestation = evaluateAmd02PrintVerification({
    manifestSignatureVerified,
    catalogIsPrintVerified: Boolean(catalogEntry?.is_print_verified),
    bookMetaIsPrintVerified: Boolean(bookDetail.data?.is_print_verified),
    catalogBookId: catalogEntry?.book_id,
    catalogEditionId: catalogEntry?.edition_id,
    bookMetaBookId: bookDetail.data?.book_id ?? null,
    bookMetaEditionId: bookDetail.data?.edition_id ?? null,
    editionLabel: bookDetail.data?.edition_label ?? null,
    publisherId: bookDetail.data?.publisher_id ?? null,
    sourceHash: bookDetail.data?.source_hash ?? null,
  });

  const passages = passagesQuery.data?.passages ?? [];
  const visiblePassageIds = new Set(passages.map((p) => p.passage_id));
  const footnotes = (passagesQuery.data?.footnotes ?? []).filter((fn) =>
    visiblePassageIds.has(fn.passage_id),
  );
  const pageMappings = passagesQuery.data?.page_mappings ?? [];
  const tocNodes = bookDetail.data?.toc_nodes ?? [];

  const activePassage =
    passages.find((p) => p.passage_id === selectedPassageId) ?? passages[0] ?? null;

  const syncedPdfPage = useMemo(() => {
    const mapped = resolvePdfPageFromMappings(pageMappings, {
      passageId: activePassage?.passage_id,
      volumeNo: activePassage?.volume_no ?? volumeNo,
      printedPageNo: activePassage?.printed_page_no ?? pageNo,
    });
    return mapped ?? activePassage?.pdf_page_no ?? pageNo;
  }, [pageMappings, activePassage, volumeNo, pageNo]);

  const pdfUrl = bookDetail.data?.pdf_object_key
    ? `${WEB_API_BASE_URL}/books/${bookDetail.data.pdf_object_key}#page=${syncedPdfPage}`
    : null;

  const controls = resolveWebReaderControls({
    bookFormat,
    activeMode,
    hasPdfArtifact: Boolean(pdfUrl),
    hasVerifiedPageMapping: pageMappings.length > 0 || activePassage?.pdf_page_no != null,
    hasTocNodes: tocNodes.length > 0,
    hasFootnotes: footnotes.length > 0,
  });

  const language = bookDetail.data?.language ?? 'ur';
  const readingFont =
    language === 'ur'
      ? 'var(--mk-font-urdu)'
      : language === 'ar'
        ? 'var(--mk-font-arabic-reading)'
        : 'var(--mk-font-english)';
  const readingLineHeight = language === 'ur' ? 2.05 : 1.8;

  const currentDeepLink = buildBookDeepLink(
    bookId,
    volumeNo,
    pageNo,
    resolvedEditionId || undefined,
  );

  const navigateToPage = (nextVol: number, nextPage: number) => {
    setSelectedPassageId(null);
    router.push(
      buildBookDeepLink(bookId, nextVol, nextPage, resolvedEditionId || undefined),
    );
  };

  const handleCopyCitation = async () => {
    const shareUrl =
      typeof window !== 'undefined'
        ? `${window.location.origin}${currentDeepLink}`
        : currentDeepLink;
    const citation = formatWebHawalaCitation({
      quoteText: activePassage?.body_display ?? '',
      bookTitle: bookDetail.data?.title ?? bookId,
      authorName: bookDetail.data?.publisher_name ?? null,
      bookFormat,
      volumeNo: activePassage?.volume_no ?? volumeNo,
      printedPageNo: activePassage?.printed_page_no ?? pageNo,
      pdfPageNo: syncedPdfPage,
      isPrintVerified: attestation.verified,
      editionLabel: bookDetail.data?.edition_label ?? null,
      deepLinkUrl: shareUrl,
    });
    try {
      await navigator.clipboard.writeText(citation);
    } catch {
      // Clipboard may be unavailable in non-secure or headless contexts.
    }
    setCopiedCitation(true);
    setTimeout(() => setCopiedCitation(false), 1800);
  };

  const handleCopyLink = async () => {
    const shareUrl =
      typeof window !== 'undefined'
        ? `${window.location.origin}${currentDeepLink}`
        : currentDeepLink;
    try {
      await navigator.clipboard.writeText(shareUrl);
    } catch {
      // Clipboard may be unavailable in non-secure or headless contexts.
    }
    setCopiedLink(true);
    setTimeout(() => setCopiedLink(false), 1800);
  };

  const handleTocJump = (node: {
    start_passage_id: string | null;
    pdf_page_no: number | null;
  }) => {
    if (node.pdf_page_no != null && node.pdf_page_no >= 1) {
      navigateToPage(volumeNo, node.pdf_page_no);
      setShowToc(false);
      return;
    }
    if (node.start_passage_id) {
      setSelectedPassageId(node.start_passage_id);
      setShowToc(false);
    }
  };

  return (
    <div
      dir="rtl"
      style={{
        height: '100vh',
        overflowY: 'auto',
        backgroundColor: 'var(--mk-bg)',
        color: 'var(--mk-text-primary)',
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
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 13,
            }}
          >
            <ArrowRight size={15} />
            <span>کتب خانہ</span>
          </Link>
          <Link
            href="/search"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 10px',
              borderRadius: 8,
              backgroundColor: 'var(--mk-footnote-bg)',
              color: 'var(--mk-accent)',
              textDecoration: 'none',
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 13,
              fontWeight: 600,
            }}
          >
            <Search size={14} />
            <span>تلاش</span>
          </Link>
          <div>
            <h1
              style={{
                margin: 0,
                paddingTop: 4,
                fontFamily: readingFont,
                fontSize: 20,
                lineHeight: 1.9,
              }}
            >
              {bookDetail.data?.title ?? bookId}
            </h1>
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                alignItems: 'center',
                gap: 8,
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 12,
                color: 'var(--mk-text-secondary)',
              }}
            >
              <span>{formatBookTypeLabel(bookFormat)}</span>
              <span>·</span>
              <span
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 4,
                  color: attestation.verified ? 'var(--mk-accent)' : 'var(--mk-text-secondary)',
                  fontWeight: attestation.verified ? 600 : 400,
                }}
              >
                <ShieldCheck size={13} />
                {attestation.badgeLabelUr}
              </span>
              {bookDetail.data?.edition_label && (
                <>
                  <span>·</span>
                  <span>{bookDetail.data.edition_label}</span>
                </>
              )}
            </div>
          </div>
        </div>

        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8 }}>
          {controls.showToc && (
            <button
              type="button"
              onClick={() => setShowToc((prev) => !prev)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                padding: '6px 10px',
                borderRadius: 6,
                border: '1px solid var(--mk-accent)',
                backgroundColor: showToc ? 'var(--mk-accent)' : 'var(--mk-footnote-bg)',
                color: showToc ? '#FFFFFF' : 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 12,
              }}
            >
              <List size={14} />
              <span>فہرستِ مضامین</span>
            </button>
          )}

          {controls.showModeSwitch && (
            <button
              type="button"
              onClick={() =>
                setActiveMode((prev) => (prev === 'unicode' ? 'pdf' : 'unicode'))
              }
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                padding: '6px 10px',
                borderRadius: 6,
                border: '1px solid var(--mk-accent)',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 12,
              }}
            >
              {activeMode === 'unicode' ? <FileText size={14} /> : <BookOpen size={14} />}
              <span>{activeMode === 'unicode' ? 'PDF صفحہ دیکھیں' : 'متن دیکھیں'}</span>
            </button>
          )}

          {controls.showHarakatToggle && (
            <button
              type="button"
              onClick={() => setHideHarakat((prev) => !prev)}
              style={{
                padding: '6px 10px',
                borderRadius: 6,
                border: '1px solid var(--mk-accent)',
                backgroundColor: hideHarakat ? 'var(--mk-accent)' : 'var(--mk-footnote-bg)',
                color: hideHarakat ? '#FFFFFF' : 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 12,
              }}
            >
              {hideHarakat ? 'اعراب دکھائیں' : 'اعراب چھپائیں'}
            </button>
          )}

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
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 12,
            }}
          >
            {WEB_THEMES.map((option) => (
              <option key={option.id} value={option.id}>
                {option.labelUr}
              </option>
            ))}
          </select>

          <button
            type="button"
            onClick={handleCopyCitation}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 10px',
              borderRadius: 6,
              border: '1px solid var(--mk-accent)',
              backgroundColor: 'var(--mk-footnote-bg)',
              color: 'var(--mk-text-primary)',
              cursor: 'pointer',
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 12,
            }}
          >
            {copiedCitation ? <Check size={14} /> : <Copy size={14} />}
            <span>{copiedCitation ? 'حوالہ کاپی ہو گیا' : 'حوالہ کاپی کریں'}</span>
          </button>

          <button
            type="button"
            onClick={handleCopyLink}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 10px',
              borderRadius: 6,
              border: '1px solid var(--mk-footnote-bg)',
              backgroundColor: 'var(--mk-footnote-bg)',
              color: 'var(--mk-text-primary)',
              cursor: 'pointer',
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 12,
            }}
          >
            {copiedLink ? <Check size={14} /> : <Link2 size={14} />}
            <span>{copiedLink ? 'ربط کاپی ہو گیا' : 'ربط کاپی کریں'}</span>
          </button>
        </div>
      </header>

      <div
        style={{
          maxWidth: 1080,
          margin: '0 auto',
          padding: '24px 20px 48px',
          display: 'grid',
          gridTemplateColumns: showToc && controls.showToc ? '260px 1fr' : '1fr',
          gap: 20,
          alignItems: 'start',
        }}
      >
        {showToc && controls.showToc && (
          <aside
            style={{
              backgroundColor: 'var(--mk-surface)',
              borderRadius: 10,
              padding: 16,
              fontFamily: 'var(--mk-font-arabic-ui)',
            }}
          >
            <h2 style={{ margin: '0 0 12px', fontSize: 15 }}>فہرستِ مضامین</h2>
            <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 6 }}>
              {tocNodes.map((node) => (
                <li key={node.node_id}>
                  <button
                    type="button"
                    onClick={() => handleTocJump(node)}
                    style={{
                      width: '100%',
                      textAlign: 'right',
                      padding: '8px 10px',
                      borderRadius: 6,
                      border: 'none',
                      backgroundColor: 'var(--mk-footnote-bg)',
                      color: 'var(--mk-text-primary)',
                      cursor: 'pointer',
                      fontFamily: 'var(--mk-font-arabic-ui)',
                      fontSize: 13,
                    }}
                  >
                    {node.title}
                    {node.pdf_page_no != null ? ` (ص ${node.pdf_page_no})` : ''}
                  </button>
                </li>
              ))}
            </ul>
          </aside>
        )}

        <main style={{ display: 'grid', gap: 16 }}>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              padding: '10px 14px',
              borderRadius: 10,
              backgroundColor: 'var(--mk-surface)',
              fontFamily: 'var(--mk-font-arabic-ui)',
              fontSize: 13,
            }}
          >
            <button
              type="button"
              disabled={pageNo <= 1}
              onClick={() => navigateToPage(volumeNo, Math.max(1, pageNo - 1))}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                padding: '6px 12px',
                borderRadius: 6,
                border: '1px solid var(--mk-footnote-bg)',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                opacity: pageNo <= 1 ? 0.5 : 1,
                cursor: pageNo <= 1 ? 'not-allowed' : 'pointer',
                fontFamily: 'var(--mk-font-arabic-ui)',
              }}
            >
              <ChevronRight size={15} />
              <span>پچھلا صفحہ</span>
            </button>

            <span>
              {isPdfOnlyFormat ? `PDF صفحہ ${pageNo}` : `جلد ${volumeNo} · صفحہ ${pageNo}`}
            </span>

            <button
              type="button"
              onClick={() => navigateToPage(volumeNo, pageNo + 1)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                padding: '6px 12px',
                borderRadius: 6,
                border: '1px solid var(--mk-footnote-bg)',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: 'var(--mk-font-arabic-ui)',
              }}
            >
              <span>اگلا صفحہ</span>
              <ChevronLeft size={15} />
            </button>
          </div>

          {(catalog.isLoading || bookDetail.isLoading || passagesQuery.isLoading) && (
            <section
              style={{
                padding: 24,
                borderRadius: 10,
                backgroundColor: 'var(--mk-surface)',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 14,
              }}
            >
              کتاب لوڈ ہو رہی ہے…
            </section>
          )}

          {!catalog.isLoading && !resolvedEditionId && (
            <section
              style={{
                padding: 24,
                borderRadius: 10,
                backgroundColor: 'var(--mk-surface)',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 14,
              }}
            >
              <p style={{ margin: '0 0 12px' }}>
                مطلوبہ کتاب فہرست میں دستیاب نہیں ہے یا سرور سے رابطہ نہیں ہو سکا۔
              </p>
              <Link href="/" style={{ color: 'var(--mk-accent)' }}>
                کتب خانے پر واپس جائیں
              </Link>
            </section>
          )}

          {(bookDetail.isError || passagesQuery.isError) && (
            <section
              style={{
                padding: 24,
                borderRadius: 10,
                backgroundColor: 'var(--mk-surface)',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 14,
                color: '#ef5350',
              }}
            >
              کتاب کا متن لوڈ نہیں ہو سکا۔ براہِ کرم دوبارہ کوشش کریں۔
            </section>
          )}

          {bookDetail.data && controls.isPdfActive && (
            <section
              style={{
                padding: 16,
                borderRadius: 10,
                backgroundColor: 'var(--mk-surface)',
              }}
            >
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                  marginBottom: 12,
                  fontFamily: 'var(--mk-font-arabic-ui)',
                  fontSize: 13,
                }}
              >
                <span>PDF صفحہ {syncedPdfPage}</span>
                {pdfUrl && (
                  <a
                    href={pdfUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    style={{ color: 'var(--mk-accent)', textDecoration: 'none' }}
                  >
                    نئی ونڈو میں PDF کھولیں
                  </a>
                )}
              </div>
              {pdfUrl ? (
                <iframe
                  title={bookDetail.data.title}
                  src={pdfUrl}
                  style={{
                    width: '100%',
                    height: '72vh',
                    border: '1px solid var(--mk-footnote-bg)',
                    borderRadius: 8,
                    backgroundColor: '#FFFFFF',
                  }}
                />
              ) : (
                <p style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 14 }}>
                  اس کتاب کی PDF فائل ابھی دستیاب نہیں ہے۔
                </p>
              )}
            </section>
          )}

          {bookDetail.data && controls.isUnicodeActive && !passagesQuery.isLoading && (
            <section
              style={{
                padding: 24,
                borderRadius: 10,
                backgroundColor: 'var(--mk-surface)',
              }}
            >
              {passages.length === 0 ? (
                <div style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 14 }}>
                  <p style={{ margin: '0 0 12px' }}>
                    اس جلد یا صفحے پر کوئی عبارت دستیاب نہیں ہے۔
                  </p>
                  {(volumeNo !== 1 || pageNo !== 1) && (
                    <button
                      type="button"
                      onClick={() => navigateToPage(1, 1)}
                      style={{
                        padding: '8px 14px',
                        borderRadius: 6,
                        border: 'none',
                        backgroundColor: 'var(--mk-accent)',
                        color: '#FFFFFF',
                        cursor: 'pointer',
                        fontFamily: 'var(--mk-font-arabic-ui)',
                      }}
                    >
                      پہلے صفحے پر جائیں
                    </button>
                  )}
                </div>
              ) : (
                <div style={{ display: 'grid', gap: 18 }}>
                  {passages.map((p) => {
                    const isSelected = activePassage?.passage_id === p.passage_id;
                    const displayBody = stripHarakatForDisplay(
                      p.body_display,
                      hideHarakat,
                    );
                    return (
                      <article
                        key={p.passage_id}
                        onClick={() => setSelectedPassageId(p.passage_id)}
                        style={{
                          padding: 16,
                          borderRadius: 8,
                          backgroundColor: isSelected
                            ? 'var(--mk-footnote-bg)'
                            : 'transparent',
                          cursor: 'pointer',
                        }}
                      >
                        <p
                          style={{
                            margin: 0,
                            fontFamily: readingFont,
                            fontSize: 22,
                            lineHeight: readingLineHeight,
                          }}
                        >
                          {displayBody}
                        </p>
                      </article>
                    );
                  })}
                </div>
              )}

              {controls.showFootnotes && (
                <div
                  style={{
                    marginTop: 24,
                    paddingTop: 16,
                    borderTop: '1px solid var(--mk-footnote-bg)',
                  }}
                >
                  <button
                    type="button"
                    onClick={() => setShowFootnotes((prev) => !prev)}
                    style={{
                      background: 'none',
                      border: 'none',
                      padding: 0,
                      marginBottom: 10,
                      cursor: 'pointer',
                      color: 'var(--mk-accent)',
                      fontFamily: 'var(--mk-font-arabic-ui)',
                      fontSize: 14,
                      fontWeight: 600,
                    }}
                  >
                    {showFootnotes ? 'حواشی چھپائیں' : `حواشی دکھائیں (${footnotes.length})`}
                  </button>
                  {showFootnotes && (
                    <div
                      style={{
                        padding: 14,
                        borderRadius: 8,
                        backgroundColor: 'var(--mk-footnote-bg)',
                        display: 'grid',
                        gap: 8,
                      }}
                    >
                      {footnotes.map((fn) => (
                        <p
                          key={fn.footnote_id}
                          style={{
                            margin: 0,
                            fontFamily: readingFont,
                            fontSize: 16,
                            lineHeight: 1.8,
                          }}
                        >
                          ({fn.marker_index}){' '}
                          {stripHarakatForDisplay(fn.body_display, hideHarakat)}
                        </p>
                      ))}
                    </div>
                  )}
                </div>
              )}
            </section>
          )}
        </main>
      </div>
    </div>
  );
}
