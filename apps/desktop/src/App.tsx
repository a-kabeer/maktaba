import React, { useEffect, useState } from 'react';
import {
  DockviewReact,
  type DockviewReadyEvent,
  type IDockviewPanelProps,
} from 'dockview-react';
import { QueryClient, QueryClientProvider, useQuery } from '@tanstack/react-query';
import {
  Bookmark,
  BookOpen,
  Check,
  Copy,
  Library,
  PenLine,
  RefreshCw,
  Search,
} from 'lucide-react';
import { themeTokens, type ThemePaletteName } from './theme/theme_tokens.g';
import {
  fetchApiHealth,
  fetchBookDetail,
  fetchBookPassages,
  fetchVerifiedCatalogManifest,
  type BookRow,
} from './lib/api';
import { evaluateAmd02PrintVerification } from './lib/amd02';
import { desktopLocalRepo } from './lib/localPersistence';
import { configureLocalPdfWorker } from './lib/pdfWorker';
import { CatalogTable } from './components/CatalogTable';
import { NotesPanel } from './components/NotesPanel';

const queryClient = new QueryClient();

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

const BOOK_METADATA: Record<string, BookPreview> = {
  'sample-ar-001': {
    title: 'مختصر الحديث التجريبي',
    author: 'المؤلف التجريبي',
    language: 'ar',
    excerpt: 'حدثنا عبد الله بن عمر في كتاب العلم والإيمان، وسنة النبي صلى الله عليه وسلم نور.',
    volumeNo: 1,
    printedPageNo: 12,
  },
  'sample-ur-002': {
    title: 'اردو علمی مقالات (تجرباتی)',
    author: 'مصنف تجرباتی',
    language: 'ur',
    excerpt: 'گھر میں علم اور ادب کی روشنی ہو تو معاشرہ سنور جاتا ہے۔',
    volumeNo: 1,
    printedPageNo: 15,
  },
};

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
    selectedBook,
    restoredTab,
    localRevision,
    onSelectBook,
    onManifestVerificationChange,
  } = React.useContext(WorkspaceContext);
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

  const allRows: BookRow[] = (catalog.data?.manifest.books ?? [])
    .filter((b) => !ignoredKeys.has(`${b.book_id}::${b.edition_id}`))
    .map((b) => {
      const meta = BOOK_METADATA[b.book_id] ?? {
        title: b.book_id,
        author: b.edition_id,
        language: b.book_id.includes('-ur-') ? ('ur' as const) : ('ar' as const),
        excerpt: '',
        volumeNo: 1,
        printedPageNo: 1,
      };
      return {
        bookId: b.book_id,
        editionId: b.edition_id,
        title: meta.title,
        author: meta.author,
        language: meta.language,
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
      dir="rtl"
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
          aria-label="کتابیں تلاش کریں"
          placeholder="کتاب، مصنف یا زبان تلاش کریں…"
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          style={{
            flex: 1,
            border: 'none',
            outline: 'none',
            background: 'transparent',
            color: palette.textPrimary,
            fontFamily: '"Noto Sans Arabic", "Inter", sans-serif',
            fontSize: 13,
          }}
        />
      </div>

      {catalog.isLoading && (
        <div style={{ fontSize: 12, opacity: 0.7, fontFamily: '"Noto Sans Arabic", sans-serif' }}>
          فہرست لوڈ ہو رہی ہے…
        </div>
      )}
      {catalog.isError && (
        <div style={{ fontSize: 12, color: palette.accent, fontFamily: '"Noto Sans Arabic", sans-serif' }}>
          فہرست دستیاب نہیں ہے۔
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
        <div
          style={{
            fontSize: 12,
            color: palette.textSecondary,
            fontFamily: '"Noto Sans Arabic", sans-serif',
          }}
        >
          کوئی کتاب نہیں ملی۔
        </div>
      )}
    </div>
  );
}

function ReaderPanel() {
  const { theme, selectedBook, manifestSignatureVerified, onLocalDataMutated } =
    React.useContext(WorkspaceContext);
  const palette = themeTokens.palettes[theme];
  const [copied, setCopied] = useState(false);
  const [bookmarkSaved, setBookmarkSaved] = useState(false);
  const [restoredProgressLabel, setRestoredProgressLabel] = useState<string | null>(null);

  const meta =
    (selectedBook && BOOK_METADATA[selectedBook.bookId]) ?? BOOK_METADATA['sample-ar-001'];
  const activeBook: BookRow = selectedBook ?? {
    bookId: 'sample-ar-001',
    editionId: 'ed-synth-1',
    title: meta.title,
    author: meta.author,
    language: meta.language,
    bookFormat: 'unicode',
    isPrintVerified: false,
    hasProvenance: false,
  };

  const bookData = useQuery({
    queryKey: ['book-detail', activeBook.bookId, activeBook.editionId],
    queryFn: () => fetchBookDetail(activeBook.bookId, activeBook.editionId),
    retry: 1,
  });

  const passageData = useQuery({
    queryKey: ['book-passages', activeBook.bookId, activeBook.editionId],
    queryFn: () => fetchBookPassages(activeBook.bookId, activeBook.editionId),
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
        if (saved) {
          setRestoredProgressLabel(
            saved.pdf_page_no ? `آخری مطالعہ: ص ${saved.pdf_page_no}` : 'آخری مطالعہ محفوظ',
          );
        } else {
          setRestoredProgressLabel(null);
        }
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
      dir="rtl"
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
          <div
            style={{
              fontFamily:
                activeBook.language === 'ur'
                  ? '"Mehr Nastaliq Web", "Noto Sans Arabic", sans-serif'
                  : '"Amiri", serif',
              fontSize: 22,
              fontWeight: 600,
            }}
          >
            {bookData.data?.title ?? meta.title}
          </div>
          <div
            style={{
              fontSize: 12,
              color: palette.textSecondary,
              fontFamily: '"Noto Sans Arabic", sans-serif',
            }}
          >
            {meta.author} · {attestation.badgeLabelUr}
            {restoredProgressLabel ? ` · ${restoredProgressLabel}` : ''}
          </div>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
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
              fontFamily: '"Noto Sans Arabic", sans-serif',
              fontSize: 12,
              cursor: 'pointer',
            }}
          >
            {bookmarkSaved ? <Check size={14} color={palette.accent} /> : <Bookmark size={14} />}
            {bookmarkSaved ? 'بک مارک محفوظ' : 'بک مارک'}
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
              fontFamily: '"Noto Sans Arabic", sans-serif',
              fontSize: 12,
              cursor: 'pointer',
            }}
          >
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? 'حوالہ کاپی ہو گیا' : 'حوالہ کاپی کریں'}
          </button>
        </div>
      </div>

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
                fontFamily:
                  activeBook.language === 'ur'
                    ? '"Mehr Nastaliq Web", "Noto Sans Arabic", sans-serif'
                    : '"Amiri", serif',
                fontSize: 20,
                lineHeight: activeBook.language === 'ur' ? 2.05 : 1.75,
              }}
            >
              <div>{p.body_display}</div>
              {(p.volume_no || p.printed_page_no) && (
                <div
                  style={{
                    marginTop: 8,
                    fontSize: 12,
                    color: palette.textSecondary,
                    fontFamily: '"Noto Sans Arabic", sans-serif',
                  }}
                >
                  {p.volume_no ? `ج ${p.volume_no} ` : ''}
                  {p.printed_page_no ? `ص ${p.printed_page_no}` : ''}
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
            fontFamily:
              activeBook.language === 'ur'
                ? '"Mehr Nastaliq Web", "Noto Sans Arabic", sans-serif'
                : '"Amiri", serif',
            fontSize: 20,
            lineHeight: activeBook.language === 'ur' ? 2.05 : 1.75,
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
            fontFamily: '"Noto Sans Arabic", sans-serif',
            fontSize: 13,
          }}
        >
          <div style={{ fontWeight: 700, marginBottom: 8 }}>حواشی</div>
          {liveFootnotes.map((fn) => (
            <div key={fn.footnote_id} style={{ marginBottom: 6 }}>
              ({fn.marker_index}) {fn.body_display}
            </div>
          ))}
        </aside>
      )}
    </div>
  );
}

function NotesDockPanel() {
  const { theme, selectedBook, localRevision } = React.useContext(WorkspaceContext);
  const palette = themeTokens.palettes[theme];
  const activeBookId = selectedBook?.bookId ?? 'sample-ar-001';
  const activeEditionId = selectedBook?.editionId ?? 'ed-synth-1';
  const activeTitle =
    selectedBook?.title ?? BOOK_METADATA[activeBookId]?.title ?? activeBookId;

  return (
    <NotesPanel
      bookId={activeBookId}
      editionId={activeEditionId}
      bookTitle={activeTitle}
      revision={localRevision}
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
  const [selectedBook, setSelectedBook] = useState<BookRow | null>(null);
  const [restoredTab, setRestoredTab] = useState<RestoredTabRef | null>(null);
  const [manifestSignatureVerified, setManifestSignatureVerified] = useState(false);
  const [localRevision, setLocalRevision] = useState(0);
  const palette = themeTokens.palettes[theme];

  useEffect(() => {
    configureLocalPdfWorker();
  }, []);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
  }, [theme]);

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
    const libraryPanel = event.api.addPanel({
      id: 'library',
      component: 'library',
      title: 'کتب خانہ',
    });
    const readerPanel = event.api.addPanel({
      id: 'reader',
      component: 'reader',
      title: 'مطالعہ',
      position: { referencePanel: libraryPanel, direction: 'right' },
    });
    event.api.addPanel({
      id: 'notes',
      component: 'notes',
      title: 'نوٹس',
      position: { referencePanel: readerPanel, direction: 'right' },
    });
  };

  return (
    <WorkspaceContext.Provider
      value={{
        theme,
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
            <strong style={{ fontFamily: '"Noto Sans Arabic", sans-serif' }}>مکتبۃ الکبیر</strong>
            <span
              style={{
                fontSize: 12,
                color: palette.textSecondary,
                fontFamily: '"Noto Sans Arabic", sans-serif',
              }}
            >
              {health.isSuccess ? 'متصل' : 'آف لائن'}
            </span>
            <button
              type="button"
              aria-label="تازہ کریں"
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
            <select
              aria-label="تھیم"
              value={theme}
              onChange={(e) => setTheme(e.target.value as ThemePaletteName)}
              style={{
                padding: '4px 8px',
                borderRadius: 6,
                border: '1px solid rgba(128,128,128,0.3)',
                backgroundColor: palette.background,
                color: palette.textPrimary,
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
