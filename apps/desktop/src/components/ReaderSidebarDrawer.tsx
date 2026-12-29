import React, { useMemo, useState } from 'react';
import { BookOpen, Clock, Info, ListTree, Search, X } from 'lucide-react';
import type { BookRow } from '../lib/api';
import type { UiLocale } from '../lib/uiLocale';

export interface FehristEntry {
  id: string;
  title: string;
  pageNo: number;
}

export interface ReaderSidebarDrawerProps {
  open: boolean;
  book: BookRow | null;
  fehrist: readonly FehristEntry[];
  history: readonly BookRow[];
  uiLocale: UiLocale;
  surfaceColor: string;
  backgroundColor: string;
  textColor: string;
  secondaryTextColor: string;
  accentColor: string;
  onClose: () => void;
  onJumpToPage?: (pageNo: number) => void;
  onSelectBook?: (book: BookRow) => void;
}

type SidebarTab = 'fehrist' | 'search' | 'history' | 'card';

const LABELS = {
  ur: {
    fehrist: 'فہرست',
    search: 'کتاب میں تلاش',
    history: 'تاریخ',
    card: 'تعارف',
    searchPlaceholder: 'موجودہ کتاب میں تلاش…',
    emptyFehrist: 'فہرست ابھی دستیاب نہیں ہے۔',
    emptyHistory: 'حالیہ مطالعہ کی تاریخ خالی ہے۔',
    noBook: 'کوئی کتاب منتخب نہیں ہے۔',
    verified: 'موافق للمطبوع',
    digital: 'ترقيم رقمي',
    close: 'بند کریں',
  },
  ar: {
    fehrist: 'الفهرس',
    search: 'بحث في الكتاب',
    history: 'السجل',
    card: 'بطاقة الكتاب',
    searchPlaceholder: 'ابحث داخل الكتاب الحالي…',
    emptyFehrist: 'الفهرس غير متوفر حالياً.',
    emptyHistory: 'سجل القراءة فارغ.',
    noBook: 'لم يتم اختيار كتاب.',
    verified: 'موافق للمطبوع',
    digital: 'ترقيم رقمي',
    close: 'إغلاق',
  },
  en: {
    fehrist: 'Contents',
    search: 'In-Book Search',
    history: 'History',
    card: 'Book Card',
    searchPlaceholder: 'Search inside current book…',
    emptyFehrist: 'Table of contents is not available yet.',
    emptyHistory: 'No recent reading history.',
    noBook: 'No book selected.',
    verified: 'Print-Verified',
    digital: 'Digital pagination',
    close: 'Close',
  },
} as const;

export function ReaderSidebarDrawer({
  open,
  book,
  fehrist,
  history,
  uiLocale,
  surfaceColor,
  backgroundColor,
  textColor,
  secondaryTextColor,
  accentColor,
  onClose,
  onJumpToPage,
  onSelectBook,
}: ReaderSidebarDrawerProps) {
  const t = LABELS[uiLocale];
  const dir = uiLocale === 'en' ? 'ltr' : 'rtl';
  const [tab, setTab] = useState<SidebarTab>('fehrist');
  const [inBookQuery, setInBookQuery] = useState('');

  const filteredFehrist = useMemo(() => {
    const q = inBookQuery.trim().normalize('NFC').toLowerCase();
    if (!q) return fehrist;
    return fehrist.filter((item) => item.title.normalize('NFC').toLowerCase().includes(q));
  }, [fehrist, inBookQuery]);

  if (!open) {
    return null;
  }

  const tabs: Array<{ id: SidebarTab; label: string; icon: React.ReactNode }> = [
    { id: 'fehrist', label: t.fehrist, icon: <ListTree size={13} /> },
    { id: 'search', label: t.search, icon: <Search size={13} /> },
    { id: 'history', label: t.history, icon: <Clock size={13} /> },
    { id: 'card', label: t.card, icon: <Info size={13} /> },
  ];

  const isVerified = Boolean(book && book.isPrintVerified && book.hasProvenance);

  return (
    <aside
      dir={dir}
      aria-label={t.fehrist}
      style={{
        width: 280,
        maxWidth: '85vw',
        height: '100%',
        display: 'flex',
        flexDirection: 'column',
        backgroundColor: surfaceColor,
        color: textColor,
        borderInlineEnd: '1px solid rgba(128,128,128,0.22)',
        fontFamily: 'var(--font-ui)',
      }}
    >
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '10px 12px',
          borderBottom: '1px solid rgba(128,128,128,0.18)',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 13 }}>
          <BookOpen size={14} color={accentColor} />
          <span>{book?.title ?? t.fehrist}</span>
        </div>
        <button
          type="button"
          aria-label={t.close}
          onClick={onClose}
          style={{ background: 'transparent', border: 'none', color: textColor, cursor: 'pointer', padding: 2 }}
        >
          <X size={15} />
        </button>
      </div>

      <div style={{ display: 'flex', gap: 4, padding: 8, flexWrap: 'wrap', borderBottom: '1px solid rgba(128,128,128,0.15)' }}>
        {tabs.map((item) => {
          const active = tab === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => setTab(item.id)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                padding: '4px 8px',
                borderRadius: 6,
                border: active ? `1px solid ${accentColor}` : '1px solid rgba(128,128,128,0.22)',
                backgroundColor: active ? accentColor : 'transparent',
                color: active ? '#fff' : textColor,
                fontFamily: 'var(--font-ui)',
                fontSize: 11,
                cursor: 'pointer',
              }}
            >
              {item.icon}
              <span>{item.label}</span>
            </button>
          );
        })}
      </div>

      <div style={{ flex: 1, overflowY: 'auto', padding: 10 }}>
        {(tab === 'fehrist' || tab === 'search') && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            {tab === 'search' && (
              <input
                type="text"
                value={inBookQuery}
                onChange={(e) => setInBookQuery(e.target.value)}
                placeholder={t.searchPlaceholder}
                aria-label={t.searchPlaceholder}
                style={{
                  width: '100%',
                  padding: '6px 8px',
                  borderRadius: 6,
                  border: '1px solid rgba(128,128,128,0.28)',
                  backgroundColor,
                  color: textColor,
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                }}
              />
            )}
            {filteredFehrist.length === 0 ? (
              <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.emptyFehrist}</div>
            ) : (
              filteredFehrist.map((entry) => (
                <button
                  key={entry.id}
                  type="button"
                  onClick={() => onJumpToPage?.(entry.pageNo)}
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    gap: 8,
                    padding: '6px 8px',
                    borderRadius: 6,
                    border: 'none',
                    backgroundColor: 'transparent',
                    color: textColor,
                    fontFamily: 'var(--font-ui)',
                    fontSize: 12,
                    cursor: 'pointer',
                    textAlign: dir === 'rtl' ? 'right' : 'left',
                  }}
                >
                  <span>{entry.title}</span>
                  <span style={{ color: secondaryTextColor, fontSize: 11 }}>{entry.pageNo}</span>
                </button>
              ))
            )}
          </div>
        )}

        {tab === 'history' && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
            {history.length === 0 ? (
              <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.emptyHistory}</div>
            ) : (
              history.map((item) => (
                <button
                  key={`${item.bookId}-${item.editionId}`}
                  type="button"
                  onClick={() => onSelectBook?.(item)}
                  style={{
                    padding: '6px 8px',
                    borderRadius: 6,
                    border: '1px solid rgba(128,128,128,0.18)',
                    backgroundColor,
                    color: textColor,
                    textAlign: dir === 'rtl' ? 'right' : 'left',
                    cursor: 'pointer',
                    fontFamily: 'var(--font-ui)',
                  }}
                >
                  <div style={{ fontSize: 12, fontWeight: 600 }}>{item.title}</div>
                  <div style={{ fontSize: 11, color: secondaryTextColor }}>{item.author}</div>
                </button>
              ))
            )}
          </div>
        )}

        {tab === 'card' && (
          book ? (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8, fontSize: 12 }}>
              <div style={{ fontWeight: 700, fontSize: 14 }}>{book.title}</div>
              <div style={{ color: secondaryTextColor }}>{book.author}</div>
              <div>
                <span
                  style={{
                    fontSize: 11,
                    padding: '2px 8px',
                    borderRadius: 999,
                    border: '1px solid rgba(128,128,128,0.28)',
                    color: isVerified ? accentColor : secondaryTextColor,
                  }}
                >
                  {isVerified ? t.verified : t.digital}
                </span>
              </div>
            </div>
          ) : (
            <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.noBook}</div>
          )
        )}
      </div>
    </aside>
  );
}
