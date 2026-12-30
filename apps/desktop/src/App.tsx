import React, { useEffect, useRef, useState } from 'react';
import {
  DockviewReact,
  type DockviewApi,
  type DockviewReadyEvent,
  type IDockviewPanelProps,
} from 'dockview-react';
import { QueryClient, QueryClientProvider, useQuery } from '@tanstack/react-query';
import {
  Bookmark,
  BookOpen,
  Check,
  Cloud,
  Copy,
  Globe,
  Library,
  PenLine,
  RefreshCw,
  Search,
  ShieldAlert,
  User,
} from 'lucide-react';
import { themeTokens, type ThemePaletteName } from './theme/theme_tokens.g';
import {
  fetchApiHealth,
  fetchBookDetail,
  fetchBookPassages,
  fetchCatalogBooks,
  fetchVerifiedCatalogManifest,
  type BookRow,
  type CatalogBookMetadata,
} from './lib/api';
import { evaluateAmd02PrintVerification } from './lib/amd02';
import { desktopLocalRepo } from './lib/localPersistence';
import { configureLocalPdfWorker } from './lib/pdfWorker';
import {
  getUiStrings,
  isUiLocale,
  loadUiLocale,
  saveUiLocale,
  UI_LOCALES,
  type UiLocale,
} from './lib/uiLocale';
import { DesktopAuthSyncClient } from './lib/authSyncClient';
import {
  DesktopAccountSyncEngine,
  type AccountSyncState,
} from './lib/accountSyncEngine';
import { CatalogTable } from './components/CatalogTable';
import { NotesPanel } from './components/NotesPanel';
import { AccountSyncPanel } from './components/AccountSyncPanel';
import { BookChooserModal } from './components/BookChooserModal';

const queryClient = new QueryClient();
const desktopAuthSyncClient = new DesktopAuthSyncClient();

interface BookPreview {
  title: string;
  author: string;
  language: 'ar' | 'ur' | 'en';
  excerpt: string;
  volumeNo: number;
  printedPageNo: number;
}

interface PassageView {
  passage_id: string;
  body_display: string;
  volume_no?: number | null;
  printed_page_no?: number | null;
  pdf_page_no?: number | null;
}

function formatHawala(verified: boolean, meta: BookPreview, titleOverride?: string): string {
  const parts = [
    meta.excerpt,
    '—',
    titleOverride ?? meta.title,
    `(${meta.author})`,
    `ج ${meta.volumeNo}`,
    `ص ${meta.printedPageNo}`,
  ];
  if (verified) parts.push('[موافق للمطبوع]');
  return parts.join(' ');
}

interface RestoredTabRef {
  bookId: string;
  editionId: string;
}

interface WorkspaceContextValue {
  theme: ThemePaletteName;
  uiLocale: UiLocale;
  selectedBook: BookRow | null;
  restoredTab: RestoredTabRef | null;
  manifestSignatureVerified: boolean;
  localRevision: number;
  onSelectBook: (book: BookRow) => void;
  onManifestVerificationChange: (verified: boolean) => void;
  onLocalDataMutated: () => void;
}

const WorkspaceContext = React.createContext<WorkspaceContextValue>({
  theme: 'light',
  uiLocale: 'ur',
  selectedBook: null,
  restoredTab: null,
  manifestSignatureVerified: false,
  localRevision: 0,
  onSelectBook: () => {},
  onManifestVerificationChange: () => {},
  onLocalDataMutated: () => {},
});

function LibraryPanel() {
  const {
    theme,
    uiLocale,
    selectedBook,
    restoredTab,
    localRevision,
    onSelectBook,
    onManifestVerificationChange,
  } = React.useContext(WorkspaceContext);
  const t = getUiStrings(uiLocale);
  const palette = themeTokens.palettes[theme];
  const [searchQuery, setSearchQuery] = useState('');
  const [ignoredKeys, setIgnoredKeys] = useState<Set<string>>(new Set());

  const catalog = useQuery({
    queryKey: ['verified-catalog'],
    queryFn: fetchVerifiedCatalogManifest,
    retry: 1,
  });

  useEffect(() => {
    onManifestVerificationChange(Boolean(catalog.data?.manifestSignatureVerified));
  }, [catalog.data?.manifestSignatureVerified, onManifestVerificationChange]);

  useEffect(() => {
    void desktopLocalRepo
      .listIgnoredBooks()
      .then((items) => {
        setIgnoredKeys(new Set(items.map((item) => `${item.book_id}::${item.edition_id}`)));
      })
      .catch(() => {});
  }, [localRevision]);

  const catalogBooksMeta = useQuery({
    queryKey: ['catalog-books-metadata'],
    queryFn: fetchCatalogBooks,
    retry: 1,
  });

  const metaByKey = React.useMemo(() => {
    const map = new Map<string, CatalogBookMetadata>();
    for (const item of catalogBooksMeta.data?.books ?? []) {
      map.set(`${item.book_id}::${item.edition_id}`, item);
      if (!map.has(item.book_id)) map.set(item.book_id, item);
    }
    return map;
  }, [catalogBooksMeta.data]);

  const allRows: BookRow[] = (catalog.data?.manifest.books ?? [])
    .filter((b) => !ignoredKeys.has(`${b.book_id}::${b.edition_id}`))
    .map((b) => {
      const meta = metaByKey.get(`${b.book_id}::${b.edition_id}`) ?? metaByKey.get(b.book_id);
      return {
        bookId: b.book_id,
        editionId: b.edition_id,
        title: meta?.title ?? b.book_id,
        author: meta?.publisher_name ?? meta?.edition_label ?? '',
        language: meta?.language ?? (b.book_id.includes('-ur-') ? 'ur' : 'ar'),
        bookFormat: b.book_format,
        isPrintVerified: b.is_print_verified,
        // List rows stay fail-closed until book detail provenance is verified in ReaderPanel.
        hasProvenance: false,
      };
    });

  useEffect(() => {
    if (!selectedBook && allRows.length > 0) {
      const preferred =
        (restoredTab &&
          allRows.find(
            (row) =>
              row.bookId === restoredTab.bookId && row.editionId === restoredTab.editionId,
          )) ??
        allRows[0];
      onSelectBook(preferred);
    }
  }, [allRows.length, restoredTab, selectedBook, onSelectBook]);

  const q = searchQuery.trim().toLowerCase();
  const filteredRows = q
    ? allRows.filter(
        (row) =>
          row.title.toLowerCase().includes(q) ||
          row.author.toLowerCase().includes(q) ||
          row.language.toLowerCase().includes(q) ||
          row.bookId.toLowerCase().includes(q),
      )
    : allRows;

  return (
    <div
      dir={t.dir}
      style={{
        height: '100%',
        overflow: 'auto',
        padding: 14,
        backgroundColor: palette.background,
        color: palette.textPrimary,
      }}
    >
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          gap: 8,
          marginBottom: 12,
          padding: '6px 10px',
          borderRadius: 8,
          backgroundColor: palette.surface,
          border: '1px solid rgba(128,128,128,0.25)',
        }}
      >
        <Search size={14} color={palette.textSecondary} />
        <input
          type="search"
          dir={t.dir}
          lang={uiLocale}
          aria-label={t.searchAriaLabel}
          placeholder={t.searchPlaceholder}
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          style={{
            flex: 1,
            border: 'none',
            outline: 'none',
            background: 'transparent',
            color: palette.textPrimary,
            fontFamily: 'var(--font-ui)',
            fontSize: 13,
            textAlign: t.dir === 'rtl' ? 'right' : 'left',
            unicodeBidi: 'plaintext',
          }}
        />
      </div>

      {catalog.isLoading && (
        <div style={{ fontSize: 12, opacity: 0.7, fontFamily: 'var(--font-ui)' }}>
          {t.catalogLoading}
        </div>
      )}
      {catalog.isError && (
        <div style={{ fontSize: 12, color: palette.accent, fontFamily: 'var(--font-ui)' }}>
          {t.catalogUnavailable}
        </div>
      )}
      {filteredRows.length > 0 && (
        <CatalogTable
          rows={filteredRows}
          selectedBookId={selectedBook?.bookId}
          onSelectBook={onSelectBook}
          accentColor={palette.accent}
        />
      )}
      {!catalog.isLoading && !catalog.isError && filteredRows.length === 0 && (
        <div style={{ fontSize: 12, color: palette.textSecondary, fontFamily: 'var(--font-ui)' }}>
          {t.catalogEmpty}
        </div>
      )}
    </div>
  );
}

function ReaderPanel() {
  const { theme, uiLocale, selectedBook, manifestSignatureVerified, onLocalDataMutated } =
    React.useContext(WorkspaceContext);
  const t = getUiStrings(uiLocale);
  const palette = themeTokens.palettes[theme];
  const [copied, setCopied] = useState(false);
  const [bookmarkSaved, setBookmarkSaved] = useState(false);
  const [restoredProgressPage, setRestoredProgressPage] = useState<number | null | undefined>(
    undefined,
  );

  const meta: BookPreview = {
    title: selectedBook?.title ?? '',
    author: selectedBook?.author ?? '',
    language: selectedBook?.language ?? 'ur',
    excerpt: '',
    volumeNo: 1,
    printedPageNo: 1,
  };
  const activeBook: BookRow = selectedBook ?? {
    bookId: '',
    editionId: '',
    title: '',
    author: '',
    language: 'ur',
    bookFormat: 'unicode',
    isPrintVerified: false,
    hasProvenance: false,
  };

  const bookData = useQuery({
    queryKey: ['book-detail', activeBook.bookId, activeBook.editionId],
    queryFn: () => fetchBookDetail(activeBook.bookId, activeBook.editionId),
    enabled: Boolean(activeBook.bookId && activeBook.editionId),
    retry: 1,
  });

  const passageData = useQuery({
    queryKey: ['book-passages', activeBook.bookId, activeBook.editionId],
    queryFn: () => fetchBookPassages(activeBook.bookId, activeBook.editionId),
    enabled: Boolean(activeBook.bookId && activeBook.editionId),
    retry: 1,
  });

  const attestation = evaluateAmd02PrintVerification({
    manifestSignatureVerified,
    catalogIsPrintVerified: activeBook.isPrintVerified,
    bookMetaIsPrintVerified: Boolean(bookData.data?.is_print_verified),
    catalogBookId: activeBook.bookId,
    catalogEditionId: activeBook.editionId,
    bookMetaBookId: bookData.data?.book_id ?? null,
    bookMetaEditionId: bookData.data?.edition_id ?? null,
    editionLabel: bookData.data?.edition_label ?? null,
    publisherId: bookData.data?.publisher_id ?? null,
    sourceHash: bookData.data?.source_hash ?? null,
  });

  const livePassages = (passageData.data?.passages ?? []) as PassageView[];
  const liveFootnotes = passageData.data?.footnotes ?? [];
  // Book content language is strictly independent from uiLocale.
  const activeLanguage = bookData.data?.language ?? activeBook.language;
  const activeDir = activeLanguage === 'en' ? 'ltr' : 'rtl';
  const primaryPassage = livePassages[0] ?? null;
  const firstPageMapping = passageData.data?.page_mappings?.[0] ?? null;
  const activePdfPage =
    primaryPassage?.pdf_page_no ?? firstPageMapping?.pdf_page_no ?? meta.printedPageNo;
  const activePrintedPage =
    primaryPassage?.printed_page_no ?? firstPageMapping?.printed_page_no ?? meta.printedPageNo;

  useEffect(() => {
    let active = true;
    void desktopLocalRepo
      .getReadingProgress(activeBook.bookId, activeBook.editionId)
      .then((saved) => {
        if (!active) return;
        setRestoredProgressPage(saved ? (saved.pdf_page_no ?? null) : undefined);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [activeBook.bookId, activeBook.editionId]);

  useEffect(() => {
    void desktopLocalRepo
      .saveReadingProgress({
        bookId: activeBook.bookId,
        editionId: activeBook.editionId,
        passageId: primaryPassage?.passage_id ?? 'p-1',
        pdfPageNo: activePdfPage,
        activeMode: 'unicode',
        scrollRatio: 0,
      })
      .catch(() => {});
  }, [activeBook.bookId, activeBook.editionId, primaryPassage?.passage_id, activePdfPage]);

  const restoredProgressLabel =
    restoredProgressPage === undefined
      ? null
      : restoredProgressPage !== null
        ? `${t.lastReadPagePrefix}${restoredProgressPage}`
        : t.lastReadSaved;

  const handleCopyCitation = async () => {
    const hawala = formatHawala(attestation.verified, meta, bookData.data?.title);
    try {
      await navigator.clipboard.writeText(hawala);
    } catch {
      // Clipboard API may be unavailable in restricted contexts.
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  };

  const handleSaveBookmark = async () => {
    try {
      await desktopLocalRepo.saveBookmark({
        bookId: activeBook.bookId,
        editionId: activeBook.editionId,
        passageId: primaryPassage?.passage_id ?? 'p-1',
        pdfPageNo: activePdfPage,
        label: `${bookData.data?.title ?? meta.title} · ص ${activePrintedPage}`,
      });
      onLocalDataMutated();
      setBookmarkSaved(true);
      setTimeout(() => setBookmarkSaved(false), 1800);
    } catch {
      // Ignore transient local storage errors.
    }
  };

  return (
    <div
      dir={t.dir}
      style={{
        height: '100%',
        overflow: 'auto',
        padding: 20,
        backgroundColor: palette.background,
        color: palette.textPrimary,
      }}
    >
      <div
        style={{
          display: 'flex',
          justifyContent: 'space-between',
          alignItems: 'center',
          gap: 12,
          marginBottom: 16,
          paddingBottom: 12,
          borderBottom: '1px solid rgba(128,128,128,0.2)',
        }}
      >
        <div>
          <div className="reader-content" lang={activeLanguage} dir={activeDir} style={{ fontSize: 22, fontWeight: 600 }}>
            {bookData.data?.title ?? meta.title}
          </div>
          <div className="reader-ui reader-meta" style={{ color: palette.textSecondary }}>
            <bdi>{meta.author}</bdi> · {attestation.badgeLabelUr}
            {restoredProgressLabel ? (
              <>
                {' · '}
                <bdi>{restoredProgressLabel}</bdi>
              </>
            ) : null}
          </div>
        </div>
        <div className="reader-ui" style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <button
            type="button"
            onClick={() => void handleSaveBookmark()}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 12px',
              borderRadius: 6,
              border: '1px solid rgba(128,128,128,0.35)',
              backgroundColor: palette.surface,
              color: palette.textPrimary,
              fontFamily: 'var(--font-ui)',
              fontSize: 12,
              whiteSpace: 'nowrap',
              cursor: 'pointer',
            }}
          >
            {bookmarkSaved ? <Check size={14} color={palette.accent} /> : <Bookmark size={14} />}
            {bookmarkSaved ? t.bookmarkSaved : t.bookmark}
          </button>
          <button
            type="button"
            onClick={() => void handleCopyCitation()}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 12px',
              borderRadius: 6,
              border: 'none',
              backgroundColor: palette.accent,
              color: '#ffffff',
              fontFamily: 'var(--font-ui)',
              fontSize: 12,
              whiteSpace: 'nowrap',
              cursor: 'pointer',
            }}
          >
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? t.citationCopied : t.copyCitation}
          </button>
        </div>
      </div>

      <div className="reader-content" lang={activeLanguage} dir={activeDir}>
        {livePassages.length > 0 ? (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
            {livePassages.map((p) => (
              <article
                key={p.passage_id}
                style={{
                  backgroundColor: palette.surface,
                  borderRadius: 8,
                  padding: 16,
                  border: '1px solid rgba(128,128,128,0.18)',
                }}
              >
                <div>{p.body_display}</div>
                {(p.volume_no || p.printed_page_no) && (
                  <div className="reader-meta" style={{ marginTop: 8, color: palette.textSecondary }}>
                    <bdi>
                      {p.volume_no ? `ج ${p.volume_no} ` : ''}
                      {p.printed_page_no ? `ص ${p.printed_page_no}` : ''}
                    </bdi>
                  </div>
                )}
              </article>
            ))}
          </div>
        ) : (
          <article
            style={{
              backgroundColor: palette.surface,
              borderRadius: 8,
              padding: 16,
              border: '1px solid rgba(128,128,128,0.18)',
            }}
          >
            {meta.excerpt}
          </article>
        )}

        {liveFootnotes.length > 0 && (
          <aside
            style={{
              marginTop: 18,
              padding: 14,
              borderRadius: 8,
              backgroundColor: palette.footnoteBg,
            }}
          >
            <div className="reader-meta" style={{ fontWeight: 700, marginBottom: 8 }}>
              {t.footnotesHeading}
            </div>
            {liveFootnotes.map((fn) => (
              <div key={fn.footnote_id} style={{ marginBottom: 6 }}>
                <bdi>({fn.marker_index})</bdi> {fn.body_display}
              </div>
            ))}
          </aside>
        )}
      </div>
    </div>
  );
}

function NotesDockPanel() {
  const { theme, uiLocale, selectedBook, localRevision } = React.useContext(WorkspaceContext);
  const palette = themeTokens.palettes[theme];
  const activeBookId = selectedBook?.bookId ?? 'sample-ar-001';
  const activeEditionId = selectedBook?.editionId ?? 'ed-synth-1';
  const activeTitle = selectedBook?.title ?? activeBookId;

  return (
    <NotesPanel
      bookId={activeBookId}
      editionId={activeEditionId}
      bookTitle={activeTitle}
      revision={localRevision}
      uiLocale={uiLocale}
      backgroundColor={palette.background}
      surfaceColor={palette.surface}
      textColor={palette.textPrimary}
      secondaryTextColor={palette.textSecondary}
      accentColor={palette.accent}
    />
  );
}

const components: Record<string, React.FC<IDockviewPanelProps>> = {
  library: () => <LibraryPanel />,
  reader: () => <ReaderPanel />,
  notes: () => <NotesDockPanel />,
};

function WorkspaceShell() {
  const [theme, setTheme] = useState<ThemePaletteName>('light');
  const [uiLocale, setUiLocale] = useState<UiLocale>(() => loadUiLocale());
  const [selectedBook, setSelectedBook] = useState<BookRow | null>(null);
  const [restoredTab, setRestoredTab] = useState<RestoredTabRef | null>(null);
  const [manifestSignatureVerified, setManifestSignatureVerified] = useState(false);
  const [localRevision, setLocalRevision] = useState(0);
  const [accountOpen, setAccountOpen] = useState(false);
  const dockviewApiRef = useRef<DockviewApi | null>(null);
  const syncEngineRef = useRef<DesktopAccountSyncEngine | null>(null);
  if (!syncEngineRef.current) {
    syncEngineRef.current = new DesktopAccountSyncEngine({
      client: desktopAuthSyncClient,
      repo: desktopLocalRepo,
      onLocalDataApplied: () => setLocalRevision((r) => r + 1),
    });
  }
  const syncEngine = syncEngineRef.current;
  const [accountState, setAccountState] = useState<AccountSyncState>(() => syncEngine.getState());
  const [bookChooserOpen, setBookChooserOpen] = useState(false);
  const [chooserBooks, setChooserBooks] = useState<BookRow[]>([]);
  const palette = themeTokens.palettes[theme];
  const t = getUiStrings(uiLocale);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'F10') {
        e.preventDefault();
        setBookChooserOpen((prev) => !prev);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);

  useEffect(() => {
    if (!bookChooserOpen) return;
    const cachedMeta = queryClient.getQueryData<{ books?: CatalogBookMetadata[] }>(['catalog-books-metadata']);
    if (cachedMeta?.books?.length) {
      setChooserBooks(
        cachedMeta.books.map((b) => ({
          bookId: b.book_id,
          editionId: b.edition_id,
          title: b.title,
          author: b.publisher_name ?? b.edition_label ?? '',
          language: b.language,
          bookFormat: b.book_format,
          isPrintVerified: b.is_print_verified,
          hasProvenance: false,
        })),
      );
      return;
    }
    const cached = queryClient.getQueryData<{ manifest?: { books?: Array<{ book_id: string; edition_id: string; book_format: BookRow['bookFormat']; is_print_verified: boolean }> } }>(['verified-catalog']);
    if (cached?.manifest?.books?.length) {
      setChooserBooks(
        cached.manifest.books.map((b) => ({
          bookId: b.book_id,
          editionId: b.edition_id,
          title: b.book_id,
          author: '',
          language: b.book_id.includes('-ur-') ? 'ur' : 'ar',
          bookFormat: b.book_format,
          isPrintVerified: b.is_print_verified,
          hasProvenance: false,
        })),
      );
    } else {
      setChooserBooks([]);
    }
  }, [bookChooserOpen]);

  useEffect(() => {
    configureLocalPdfWorker();
  }, []);

  useEffect(() => {
    const unsubscribe = syncEngine.subscribe(setAccountState);
    void syncEngine.initialize();
    return unsubscribe;
  }, [syncEngine]);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
  }, [theme]);

  useEffect(() => {
    // Only update document-level UI locale/direction; book content stays independent via .reader-content[lang].
    document.documentElement.lang = uiLocale;
    document.documentElement.dir = t.dir;
    saveUiLocale(uiLocale);

    const api = dockviewApiRef.current;
    if (api) {
      api.getPanel('library')?.api.setTitle(t.tabLibrary);
      api.getPanel('reader')?.api.setTitle(t.tabReader);
      api.getPanel('notes')?.api.setTitle(t.tabNotes);
    }
  }, [uiLocale, t.dir, t.tabLibrary, t.tabReader, t.tabNotes]);

  useEffect(() => {
    let active = true;
    void desktopLocalRepo
      .getLatestAutosaveSession()
      .then((restored) => {
        if (!active || !restored || restored.tabs.length === 0) return;
        const tab = restored.tabs[restored.record.active_tab_idx] ?? restored.tabs[0];
        if (!tab?.book_id) return;
        setRestoredTab({ bookId: tab.book_id, editionId: tab.edition_id });
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    if (!selectedBook) return;
    void desktopLocalRepo
      .saveAutosaveSession(
        [
          {
            book_id: selectedBook.bookId,
            edition_id: selectedBook.editionId,
          },
        ],
        0,
      )
      .catch(() => {});
  }, [selectedBook?.bookId, selectedBook?.editionId]);

  const health = useQuery({
    queryKey: ['api-health'],
    queryFn: fetchApiHealth,
    retry: 1,
  });

  const onReady = (event: DockviewReadyEvent) => {
    dockviewApiRef.current = event.api;
    const libraryPanel = event.api.addPanel({
      id: 'library',
      component: 'library',
      title: t.tabLibrary,
    });
    const readerPanel = event.api.addPanel({
      id: 'reader',
      component: 'reader',
      title: t.tabReader,
      position: { referencePanel: libraryPanel, direction: 'right' },
    });
    event.api.addPanel({
      id: 'notes',
      component: 'notes',
      title: t.tabNotes,
      position: { referencePanel: readerPanel, direction: 'right' },
    });
  };

  const accountBadgeLabel = accountState.deviceRevoked
    ? t.modeSignInNeeded
    : accountState.mode === 'authenticatedSynced'
      ? t.modeSynced
      : accountState.mode === 'authenticatedLocalOnly'
        ? t.modeLocalOnly
        : t.modeGuest;

  return (
    <WorkspaceContext.Provider
      value={{
        theme,
        uiLocale,
        selectedBook,
        restoredTab,
        manifestSignatureVerified,
        localRevision,
        onSelectBook: setSelectedBook,
        onManifestVerificationChange: setManifestSignatureVerified,
        onLocalDataMutated: () => setLocalRevision((r) => r + 1),
      }}
    >
      <div
        dir={t.dir}
        style={{
          height: '100vh',
          display: 'flex',
          flexDirection: 'column',
          backgroundColor: palette.background,
          color: palette.textPrimary,
        }}
      >
        <header
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '10px 16px',
            borderBottom: '1px solid rgba(128,128,128,0.2)',
            backgroundColor: palette.surface,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <BookOpen size={18} color={palette.accent} />
            <strong style={{ fontFamily: 'var(--font-ui)' }}>{t.appTitle}</strong>
            <span
              style={{
                fontSize: 12,
                color: palette.textSecondary,
                fontFamily: 'var(--font-ui)',
              }}
            >
              {health.isSuccess ? t.statusOnline : t.statusOffline}
            </span>
            <button
              type="button"
              aria-label={t.refreshLabel}
              onClick={() => {
                void health.refetch();
                void queryClient.invalidateQueries({ queryKey: ['verified-catalog'] });
              }}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                border: '1px solid rgba(128,128,128,0.3)',
                background: 'transparent',
                color: palette.textPrimary,
                borderRadius: 6,
                padding: '4px 6px',
                cursor: 'pointer',
              }}
            >
              <RefreshCw size={13} />
            </button>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <Library size={14} />
            <PenLine size={14} />
            <button
              type="button"
              aria-label={t.accountPanelTitle}
              onClick={() => setAccountOpen(true)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                padding: '4px 10px',
                borderRadius: 6,
                border: accountState.deviceRevoked
                  ? '1px solid #d32f2f'
                  : '1px solid rgba(128,128,128,0.3)',
                backgroundColor: palette.background,
                color: accountState.deviceRevoked ? '#d32f2f' : palette.textPrimary,
                fontFamily: 'var(--font-ui)',
                fontSize: 12,
                cursor: 'pointer',
                whiteSpace: 'nowrap',
              }}
            >
              {accountState.deviceRevoked ? (
                <ShieldAlert size={14} />
              ) : accountState.mode === 'authenticatedSynced' ? (
                <Cloud size={14} color={palette.accent} />
              ) : (
                <User size={14} />
              )}
              <span>
                {t.accountButtonLabel} · {accountBadgeLabel}
              </span>
            </button>
            <label
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                color: palette.textPrimary,
                fontFamily: 'var(--font-ui)',
                fontSize: 12,
              }}
            >
              <Globe size={14} />
              <select
                aria-label={t.uiLanguageLabel}
                value={uiLocale}
                onChange={(e) => {
                  const next = e.target.value;
                  if (isUiLocale(next)) setUiLocale(next);
                }}
                style={{
                  padding: '4px 8px',
                  borderRadius: 6,
                  border: '1px solid rgba(128,128,128,0.3)',
                  backgroundColor: palette.background,
                  color: palette.textPrimary,
                  fontFamily: 'var(--font-ui)',
                }}
              >
                {UI_LOCALES.map((opt) => (
                  <option key={opt.code} value={opt.code}>
                    {opt.label}
                  </option>
                ))}
              </select>
            </label>
            <select
              aria-label={t.themeLabel}
              value={theme}
              onChange={(e) => setTheme(e.target.value as ThemePaletteName)}
              style={{
                padding: '4px 8px',
                borderRadius: 6,
                border: '1px solid rgba(128,128,128,0.3)',
                backgroundColor: palette.background,
                color: palette.textPrimary,
                fontFamily: 'var(--font-ui)',
              }}
            >
              <option value="light">Light</option>
              <option value="sepia">Sepia</option>
              <option value="dark">Dark</option>
              <option value="amoled">AMOLED</option>
            </select>
          </div>
        </header>

        <main style={{ flex: 1, minHeight: 0 }}>
          <DockviewReact onReady={onReady} components={components} />
        </main>

        <AccountSyncPanel
          open={accountOpen}
          onClose={() => setAccountOpen(false)}
          engine={syncEngine}
          state={accountState}
          uiLocale={uiLocale}
          backgroundColor={palette.background}
          surfaceColor={palette.surface}
          textColor={palette.textPrimary}
          secondaryTextColor={palette.textSecondary}
          accentColor={palette.accent}
        />

        <BookChooserModal
          open={bookChooserOpen}
          books={chooserBooks}
          uiLocale={uiLocale}
          backgroundColor={palette.background}
          surfaceColor={palette.surface}
          textColor={palette.textPrimary}
          secondaryTextColor={palette.textSecondary}
          accentColor={palette.accent}
          onClose={() => setBookChooserOpen(false)}
          onSelectBook={(book) => setSelectedBook(book)}
        />
      </div>
    </WorkspaceContext.Provider>
  );
}

export function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <WorkspaceShell />
    </QueryClientProvider>
  );
}

export default App;
