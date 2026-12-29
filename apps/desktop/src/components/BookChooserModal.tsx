import React, { useEffect, useMemo, useRef, useState } from 'react';
import { BookOpen, Search, X } from 'lucide-react';
import type { BookRow } from '../lib/api';
import { filterBooksForChooser } from '../lib/researchExports';
import type { UiLocale } from '../lib/uiLocale';

export interface BookChooserModalProps {
  open: boolean;
  books: readonly BookRow[];
  uiLocale: UiLocale;
  backgroundColor: string;
  surfaceColor: string;
  textColor: string;
  secondaryTextColor: string;
  accentColor: string;
  onClose: () => void;
  onSelectBook: (book: BookRow) => void;
}

const LABELS = {
  ur: {
    title: 'فوری کتاب انتخاب',
    placeholder: 'کتاب، مصنف یا شناختی نام تلاش کریں…',
    all: 'سب',
    ur: 'اردو',
    ar: 'عربی',
    en: 'انگریزی',
    empty: 'کوئی کتاب نہیں ملی۔',
    verified: 'موافق للمطبوع',
    digital: 'ترقيم رقمي',
    close: 'بند کریں',
  },
  ar: {
    title: 'اختيار الكتاب السريع',
    placeholder: 'ابحث باسم الكتاب أو المؤلف…',
    all: 'الكل',
    ur: 'الأردية',
    ar: 'العربية',
    en: 'الإنجليزية',
    empty: 'لا توجد كتب مطابقة.',
    verified: 'موافق للمطبوع',
    digital: 'ترقيم رقمي',
    close: 'إغلاق',
  },
  en: {
    title: 'Instant Book Chooser',
    placeholder: 'Filter by title, author, or ID…',
    all: 'All',
    ur: 'Urdu',
    ar: 'Arabic',
    en: 'English',
    empty: 'No matching books found.',
    verified: 'Print-Verified',
    digital: 'Digital pagination',
    close: 'Close',
  },
} as const;

export function BookChooserModal({
  open,
  books,
  uiLocale,
  backgroundColor,
  surfaceColor,
  textColor,
  secondaryTextColor,
  accentColor,
  onClose,
  onSelectBook,
}: BookChooserModalProps) {
  const t = LABELS[uiLocale];
  const dir = uiLocale === 'en' ? 'ltr' : 'rtl';
  const [query, setQuery] = useState('');
  const [langFilter, setLangFilter] = useState<'all' | 'ur' | 'ar' | 'en'>('all');
  const [activeIndex, setActiveIndex] = useState(0);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const filtered = useMemo(
    () => filterBooksForChooser(books, query, langFilter),
    [books, query, langFilter],
  );

  useEffect(() => {
    if (open) {
      setQuery('');
      setActiveIndex(0);
      setTimeout(() => inputRef.current?.focus(), 0);
    }
  }, [open]);

  useEffect(() => {
    setActiveIndex(0);
  }, [query, langFilter]);

  if (!open) {
    return null;
  }

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      onClose();
      return;
    }
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setActiveIndex((idx) => (filtered.length === 0 ? 0 : (idx + 1) % filtered.length));
      return;
    }
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      setActiveIndex((idx) =>
        filtered.length === 0 ? 0 : (idx - 1 + filtered.length) % filtered.length,
      );
      return;
    }
    if (e.key === 'Enter' && filtered[activeIndex]) {
      e.preventDefault();
      onSelectBook(filtered[activeIndex]);
      onClose();
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={t.title}
      dir={dir}
      onKeyDown={handleKeyDown}
      onClick={onClose}
      style={{
        position: 'fixed',
        inset: 0,
        zIndex: 1000,
        backgroundColor: 'rgba(0,0,0,0.45)',
        display: 'flex',
        alignItems: 'flex-start',
        justifyContent: 'center',
        paddingTop: '10vh',
      }}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        style={{
          width: 'min(640px, 92vw)',
          maxHeight: '72vh',
          display: 'flex',
          flexDirection: 'column',
          borderRadius: 12,
          backgroundColor: surfaceColor,
          color: textColor,
          border: '1px solid rgba(128,128,128,0.28)',
          boxShadow: '0 20px 50px rgba(0,0,0,0.28)',
          overflow: 'hidden',
        }}
      >
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '12px 14px',
            borderBottom: '1px solid rgba(128,128,128,0.2)',
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontWeight: 700, fontFamily: 'var(--font-ui)' }}>
            <BookOpen size={16} color={accentColor} />
            <span>{t.title}</span>
            <kbd
              style={{
                fontSize: 11,
                padding: '1px 6px',
                borderRadius: 4,
                border: '1px solid rgba(128,128,128,0.3)',
                color: secondaryTextColor,
              }}
            >
              F10
            </kbd>
          </div>
          <button
            type="button"
            aria-label={t.close}
            onClick={onClose}
            style={{
              background: 'transparent',
              border: 'none',
              color: textColor,
              cursor: 'pointer',
              padding: 4,
            }}
          >
            <X size={16} />
          </button>
        </div>

        <div style={{ padding: '10px 14px', display: 'flex', flexDirection: 'column', gap: 8 }}>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: 8,
              padding: '6px 10px',
              borderRadius: 8,
              border: '1px solid rgba(128,128,128,0.3)',
              backgroundColor,
            }}
          >
            <Search size={14} color={secondaryTextColor} />
            <input
              ref={inputRef}
              type="text"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t.placeholder}
              aria-label={t.placeholder}
              style={{
                flex: 1,
                border: 'none',
                outline: 'none',
                background: 'transparent',
                color: textColor,
                fontFamily: 'var(--font-ui)',
                fontSize: 13,
              }}
            />
          </div>

          <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
            {(['all', 'ur', 'ar', 'en'] as const).map((code) => {
              const selected = langFilter === code;
              return (
                <button
                  key={code}
                  type="button"
                  onClick={() => setLangFilter(code)}
                  style={{
                    padding: '3px 10px',
                    borderRadius: 999,
                    border: selected ? `1px solid ${accentColor}` : '1px solid rgba(128,128,128,0.28)',
                    backgroundColor: selected ? accentColor : 'transparent',
                    color: selected ? '#fff' : textColor,
                    fontFamily: 'var(--font-ui)',
                    fontSize: 12,
                    cursor: 'pointer',
                  }}
                >
                  {t[code]}
                </button>
              );
            })}
          </div>
        </div>

        <div style={{ flex: 1, overflowY: 'auto', padding: '0 10px 12px' }}>
          {filtered.length === 0 ? (
            <div style={{ padding: 20, textAlign: 'center', color: secondaryTextColor, fontSize: 13 }}>
              {t.empty}
            </div>
          ) : (
            filtered.map((book, idx) => {
              const isActive = idx === activeIndex;
              const isVerified = book.isPrintVerified && book.hasProvenance;
              return (
                <button
                  key={`${book.bookId}-${book.editionId}`}
                  type="button"
                  onMouseEnter={() => setActiveIndex(idx)}
                  onClick={() => {
                    onSelectBook(book);
                    onClose();
                  }}
                  style={{
                    width: '100%',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    gap: 10,
                    padding: '8px 10px',
                    borderRadius: 8,
                    border: 'none',
                    backgroundColor: isActive ? 'rgba(128,128,128,0.14)' : 'transparent',
                    color: textColor,
                    textAlign: dir === 'rtl' ? 'right' : 'left',
                    cursor: 'pointer',
                    fontFamily: 'var(--font-ui)',
                  }}
                >
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
                    <span style={{ fontSize: 14, fontWeight: 600 }}>{book.title}</span>
                    <span style={{ fontSize: 12, color: secondaryTextColor }}>{book.author}</span>
                  </div>
                  <span
                    style={{
                      fontSize: 11,
                      padding: '2px 8px',
                      borderRadius: 999,
                      border: '1px solid rgba(128,128,128,0.28)',
                      color: isVerified ? accentColor : secondaryTextColor,
                      whiteSpace: 'nowrap',
                    }}
                  >
                    {isVerified ? t.verified : t.digital}
                  </span>
                </button>
              );
            })
          )}
        </div>
      </div>
    </div>
  );
}
