import React, { useEffect, useState } from 'react';
import {
  DockviewReact,
  type DockviewReadyEvent,
  type IDockviewPanelProps,
} from 'dockview-react';
import { QueryClient, QueryClientProvider, useQuery } from '@tanstack/react-query';
import { BookOpen, Copy, Check, Library, PenLine, RefreshCw, Search } from 'lucide-react';
import { themeTokens, type ThemePaletteName } from './theme/theme_tokens.g';
import { fetchApiHealth, fetchBookDetail, fetchBookPassages, fetchCatalog, type BookRow } from './lib/api';
import { configureLocalPdfWorker } from './lib/pdfWorker';
import { CatalogTable } from './components/CatalogTable';
import { NotesEditor } from './components/NotesEditor';

const queryClient = new QueryClient();

interface BookPreview {
  title: string;
  author: string;
  language: 'ar' | 'ur' | 'en';
  volumeNo: number;
  printedPageNo: number;
  excerpt: string;
}

const BOOK_METADATA: Record<string, BookPreview> = {
  'sample-ar-001': {
    title: 'مختصر الحديث التجريبي',
    author: 'المؤلف التجريبي',
    language: 'ar',
    volumeNo: 1,
    printedPageNo: 3,
    excerpt: 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وله سنة حسنة.',
  },
  'sample-ur-002': {
    title: 'نمونہ اردو شرح و لغت',
    author: 'مصنف نمونہ',
    language: 'ur',
    volumeNo: 1,
    printedPageNo: 12,
    excerpt: 'گھر میں علم اور کتاب کی روشنی ہر ہفتہ بڑھتی ہے۔',
  },
};

function formatHawala(book: BookRow, meta: BookPreview): string {
  const verified = book.isPrintVerified && book.hasProvenance;
  const parts = [
    meta.excerpt,
    '—',
    meta.title,
    `(${meta.author})`,
    `ج ${meta.volumeNo}`,
    `ص ${meta.printedPageNo}`,
  ];
  if (verified) {
    parts.push('[موافق للمطبوع]');
  }
  return parts.join(' ');
}

interface WorkspaceContextValue {
  theme: ThemePaletteName;
  selectedBook: BookRow | null;
  onSelectBook: (book: BookRow) => void;
}

const WorkspaceContext = React.createContext<WorkspaceContextValue>({
  theme: 'light',
  selectedBook: null,
  onSelectBook: () => {},
});

function LibraryPanel() {
  const { theme, selectedBook, onSelectBook } = React.useContext(WorkspaceContext);
  const palette = themeTokens.palettes[theme];
  const [searchQuery, setSearchQuery] = useState('');

  const catalog = useQuery({
    queryKey: ['catalog'],
    queryFn: fetchCatalog,
    retry: 1,
  });

  const allRows: BookRow[] = (catalog.data?.books ?? []).map((b) => {
    const meta = BOOK_METADATA[b.book_id] ?? {
      title: b.book_id,
      author: b.edition_id,
      language: b.book_id.includes('-ur-') ? 'ur' : 'ar',
    };
    return {
      bookId: b.book_id,
      editionId: b.edition_id,
      title: meta.title,
      author: meta.author,
      language: meta.language,
      bookFormat: b.book_format,
      isPrintVerified: b.is_print_verified,
      // The catalog response currently carries artifact hashes only. AMD-02 also
      // requires a verified signature, edition, publisher, and source hash.
      // Fail closed until the API exposes and this client verifies all evidence.
      hasProvenance: false,
    };
  });

  useEffect(() => {
    if (!selectedBook && allRows.length > 0) {
      onSelectBook(allRows[0]);
    }
  }, [allRows.length, selectedBook, onSelectBook]);

  const q = searchQuery.trim().toLowerCase();
  const filteredRows = q
    ? allRows.filter(
        (r) =>
          r.title.toLowerCase().includes(q) ||
          r.author.toLowerCase().includes(q) ||
          r.language.toLowerCase().includes(q) ||
          r.bookId.toLowerCase().includes(q),
      )
    : allRows;

  return (
    <div style={{ padding: 12, fontFamily: '"Inter", sans-serif', overflow: 'auto', height: '100%' }}>
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          gap: 8,
          marginBottom: 12,
          padding: '6px 10px',
          borderRadius: 6,
          backgroundColor: palette.footnoteBg,
          border: `1px solid ${palette.textSecondary}33`,
        }}
      >
        <Search size={14} color={palette.textSecondary} />
        <input
          type="search"
          aria-label="Search catalog"
          placeholder="Search title, author, or language…"
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          style={{
            flex: 1,
            border: 'none',
            outline: 'none',
            backgroundColor: 'transparent',
            color: palette.textPrimary,
            fontFamily: '"Inter", "Noto Sans Arabic", sans-serif',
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
        <div style={{ fontSize: 12, color: '#ef5350', fontFamily: '"Noto Sans Arabic", sans-serif' }}>
          فہرست لوڈ نہ ہو سکی۔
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
        <div style={{ fontSize: 12, color: palette.textSecondary, fontFamily: '"Noto Sans Arabic", sans-serif' }}>
          کوئی کتاب نہیں ملی۔
        </div>
      )}
    </div>
  );
}

function ReaderPanel() {
  const { theme, selectedBook } = React.useContext(WorkspaceContext);
  const palette = themeTokens.palettes[theme];
  const [copied, setCopied] = useState(false);

  const meta =
    (selectedBook && BOOK_METADATA[selectedBook.bookId]) ??
    BOOK_METADATA['sample-ar-001'];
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
  const verified = activeBook.isPrintVerified && activeBook.hasProvenance;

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

  const livePassages = passageData.data?.passages ?? [];
  const liveFootnotes = passageData.data?.footnotes ?? [];

  const handleCopyCitation = async () => {
    const hawala = formatHawala(activeBook, meta);
    try {
      await navigator.clipboard.writeText(hawala);
    } catch {
      // Clipboard API may be blocked in non-interactive headless contexts.
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  };

  return (
    <div dir="rtl" style={{ padding: 20, overflow: 'auto', height: '100%' }}>
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 10,
          marginBottom: 14,
          paddingBottom: 10,
          borderBottom: `1px solid ${palette.footnoteBg}`,
        }}
      >
        <div>
          <div
            style={{
              fontFamily:
                meta.language === 'ur'
                  ? '"Mehr Nastaliq Web", sans-serif'
                  : '"Amiri", "Noto Sans Arabic", serif',
              fontSize: 22,
              fontWeight: 600,
            }}
          >
            {bookData.data?.title ?? meta.title}
          </div>
          <div style={{ fontSize: 12, color: palette.textSecondary, fontFamily: '"Noto Sans Arabic", sans-serif' }}>
            {meta.author} · {verified ? 'موافق للمطبوع' : 'ترقيم رقمي'}
          </div>
        </div>
        <button
          type="button"
          onClick={handleCopyCitation}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 6,
            padding: '6px 12px',
            borderRadius: 6,
            border: `1px solid ${palette.accent}66`,
            backgroundColor: palette.footnoteBg,
            color: palette.textPrimary,
            cursor: 'pointer',
            fontFamily: '"Noto Sans Arabic", sans-serif',
            fontSize: 12,
            whiteSpace: 'nowrap',
          }}
        >
          {copied ? <Check size={14} color={palette.accent} /> : <Copy size={14} color={palette.accent} />}
          <span>{copied ? 'کاپی ہو گیا' : 'حوالہ'}</span>
        </button>
      </div>

      {livePassages.length > 0 ? (
        <div style={{ display: 'grid', gap: 14 }}>
          {livePassages.map((p) => (
            <p
              key={p.passage_id}
              lang={meta.language}
              style={{
                margin: 0,
                fontFamily:
                  meta.language === 'ur'
                    ? '"Mehr Nastaliq Web", sans-serif'
                    : '"Amiri", "Noto Sans Arabic", serif',
                fontSize: meta.language === 'ur' ? 22 : 24,
                lineHeight: meta.language === 'ur' ? 2.2 : 1.9,
              }}
            >
              {p.body_display}
            </p>
          ))}
        </div>
      ) : (
        <p
          lang={meta.language}
          style={{
            margin: 0,
            fontFamily:
              meta.language === 'ur'
                ? '"Mehr Nastaliq Web", sans-serif'
                : '"Amiri", "Noto Sans Arabic", serif',
            fontSize: meta.language === 'ur' ? 22 : 24,
            lineHeight: meta.language === 'ur' ? 2.2 : 1.9,
          }}
        >
          {meta.excerpt}
        </p>
      )}

      {liveFootnotes.length > 0 && (
        <div
          style={{
            marginTop: 20,
            padding: 12,
            borderRadius: 8,
            backgroundColor: palette.footnoteBg,
          }}
        >
          <div
            style={{
              fontFamily: '"Noto Sans Arabic", sans-serif',
              fontSize: 13,
              fontWeight: 600,
              color: palette.accent,
              marginBottom: 8,
            }}
          >
            حواشی
          </div>
          {liveFootnotes.map((fn) => (
            <div
              key={fn.footnote_id}
              style={{
                fontFamily:
                  meta.language === 'ur'
                    ? '"Mehr Nastaliq Web", sans-serif'
                    : '"Amiri", "Noto Sans Arabic", serif',
                fontSize: meta.language === 'ur' ? 18 : 17,
                lineHeight: meta.language === 'ur' ? 2.1 : 1.7,
              }}
            >
              (¬{fn.marker_index}) {fn.body_display}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

const components: Record<string, React.FC<IDockviewPanelProps>> = {
  library: () => <LibraryPanel />,
  reader: () => <ReaderPanel />,
  notes: () => <NotesEditor />,
};

function WorkspaceShell() {
  const [theme, setTheme] = useState<ThemePaletteName>('light');
  const [selectedBook, setSelectedBook] = useState<BookRow | null>(null);
  const palette = themeTokens.palettes[theme];

  useEffect(() => {
    configureLocalPdfWorker();
  }, []);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
  }, [theme]);

  const health = useQuery({
    queryKey: ['api-health'],
    queryFn: fetchApiHealth,
    refetchInterval: 15_000,
    retry: 1,
  });

  const onReady = (event: DockviewReadyEvent) => {
    const libraryPanel = event.api.addPanel({
      id: 'library',
      component: 'library',
      title: 'Library',
    });
    const readerPanel = event.api.addPanel({
      id: 'reader',
      component: 'reader',
      title: 'Reader',
      position: { referencePanel: libraryPanel, direction: 'right' },
    });
    event.api.addPanel({
      id: 'notes',
      component: 'notes',
      title: 'Notes',
      position: { referencePanel: readerPanel, direction: 'right' },
    });
  };

  return (
    <WorkspaceContext.Provider
      value={{ theme, selectedBook, onSelectBook: setSelectedBook }}
    >
      <div
        style={{
          height: '100vh',
          display: 'flex',
          flexDirection: 'column',
          backgroundColor: palette.background,
          color: palette.textPrimary,
          fontFamily: '"Inter", system-ui, sans-serif',
        }}
      >
        <header
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '8px 16px',
            backgroundColor: palette.surface,
            borderBottom: `1px solid ${palette.footnoteBg}`,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <BookOpen size={18} color={palette.accent} />
            <strong>Maktabatul Kabeer</strong>
            <span
              style={{
                fontSize: 12,
                color: palette.textSecondary,
                fontFamily: '"Noto Sans Arabic", sans-serif',
              }}
            >
              {health.isSuccess ? 'آن لائن' : 'آف لائن'}
            </span>
            <button
              type="button"
              onClick={() => health.refetch()}
              title="دوبارہ جانچیں"
              aria-label="دوبارہ جانچیں"
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                padding: '4px 8px',
                borderRadius: 6,
                border: `1px solid ${palette.textSecondary}44`,
                backgroundColor: palette.footnoteBg,
                color: palette.textPrimary,
                cursor: 'pointer',
              }}
            >
              <RefreshCw size={14} />
            </button>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Library size={14} />
            <PenLine size={14} />
            <select
              aria-label="Theme"
              value={theme}
              onChange={(e) => setTheme(e.target.value as ThemePaletteName)}
              style={{
                padding: '4px 8px',
                borderRadius: 6,
                border: `1px solid ${palette.textSecondary}44`,
                backgroundColor: palette.footnoteBg,
                color: palette.textPrimary,
                cursor: 'pointer',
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
          <DockviewReact components={components} onReady={onReady} />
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
