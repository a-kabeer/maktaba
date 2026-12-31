'use client';

import React, { useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { useQuery } from '@tanstack/react-query';
import { BookOpen, Search, ShieldCheck } from 'lucide-react';
import { getCatalogBooks, type WebCatalogBookMetadata } from '../lib/api';
import { buildBookDeepLink, formatBookTypeLabel } from '../lib/reader';
import { formatLanguageLabelUr } from '../lib/libraryFilters';
import {
  CHOOSER_SEARCH_SCOPE_OPTIONS,
  filterChooserBooks,
  formatMetadataField,
  resolveBookVerificationBadge,
  type ChooserSearchScope,
} from '../lib/bookChooser';
import { Badge, Modal } from './ui';

export type { ChooserSearchScope } from '../lib/bookChooser';

export interface BookChooserModalProps {
  open: boolean;
  onClose: () => void;
  /**
   * Authoritative signed-manifest verification state. Defaults fail-closed to false
   * so unverified catalog payloads never render a print-verified badge.
   */
  manifestSignatureVerified?: boolean;
}

export function BookChooserModal({
  open,
  onClose,
  manifestSignatureVerified = false,
}: BookChooserModalProps) {
  const router = useRouter();
  const inputRef = useRef<HTMLInputElement | null>(null);
  const [query, setQuery] = useState('');
  const [scope, setScope] = useState<ChooserSearchScope>('title_author');
  const [activeIndex, setActiveIndex] = useState(0);

  const catalogQuery = useQuery({
    queryKey: ['web-catalog-books'],
    queryFn: getCatalogBooks,
    enabled: open,
    staleTime: 60_000,
    retry: 1,
  });

  useEffect(() => {
    if (open) {
      setActiveIndex(0);
      setTimeout(() => inputRef.current?.focus(), 0);
    }
  }, [open]);

  const matches = useMemo(() => {
    const books: WebCatalogBookMetadata[] = catalogQuery.data?.books ?? [];
    return filterChooserBooks(books, query, scope);
  }, [catalogQuery.data, query, scope]);

  useEffect(() => {
    if (activeIndex >= matches.length) {
      setActiveIndex(Math.max(0, matches.length - 1));
    }
  }, [matches.length, activeIndex]);

  const selectedBook = matches[activeIndex] ?? null;
  const selectedBadge = selectedBook
    ? resolveBookVerificationBadge(selectedBook, { manifestSignatureVerified })
    : null;

  const openBook = (book: WebCatalogBookMetadata) => {
    onClose();
    router.push(buildBookDeepLink(book.book_id, 1, 1, book.edition_id));
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setActiveIndex((idx) => (matches.length ? (idx + 1) % matches.length : 0));
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      setActiveIndex((idx) =>
        matches.length ? (idx - 1 + matches.length) % matches.length : 0,
      );
    } else if (e.key === 'Enter' && selectedBook) {
      e.preventDefault();
      openBook(selectedBook);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="کتاب منتخب کریں (F10)"
      maxWidth={720}
    >
      <div
        dir="rtl"
        data-testid="book-chooser-modal"
        style={{ display: 'grid', gap: 12 }}
        onKeyDown={handleKeyDown}
      >
        <div
          style={{
            display: 'flex',
            flexWrap: 'wrap',
            alignItems: 'center',
            gap: 8,
            padding: '6px 10px',
            borderRadius: 'var(--mk-radius-md)',
            border: '1px solid var(--mk-border-strong)',
            backgroundColor: 'var(--mk-bg)',
          }}
        >
          <Search size={16} color="var(--mk-text-secondary)" aria-hidden="true" />
          <input
            ref={inputRef}
            type="search"
            value={query}
            onChange={(e) => {
              setQuery(e.target.value);
              setActiveIndex(0);
            }}
            placeholder="کتاب تلاش کریں…"
            aria-label="کتاب تلاش کریں"
            data-testid="book-chooser-search"
            className="mk-shell-search-input"
            style={{ fontSize: 14 }}
          />
          <select
            aria-label="تلاش کا دائرہ"
            data-testid="book-chooser-scope"
            value={scope}
            onChange={(e) => setScope(e.target.value as ChooserSearchScope)}
            className="mk-shell-search-select"
          >
            {CHOOSER_SEARCH_SCOPE_OPTIONS.map((opt) => (
              <option key={opt.value} value={opt.value}>
                {opt.labelUr}
              </option>
            ))}
          </select>
        </div>

        <div
          role="listbox"
          aria-label="دستیاب کتب"
          data-testid="book-chooser-list"
          style={{
            display: 'grid',
            gap: 6,
            maxHeight: 260,
            overflowY: 'auto',
          }}
        >
          {catalogQuery.isLoading && (
            <p className="mk-book-card__meta" style={{ margin: '12px 0' }}>
              فہرست لوڈ ہو رہی ہے…
            </p>
          )}
          {!catalogQuery.isLoading && matches.length === 0 && (
            <p className="mk-book-card__meta" style={{ margin: '12px 0' }}>
              کوئی کتاب نہیں ملی۔
            </p>
          )}
          {matches.map((book, idx) => {
            const active = idx === activeIndex;
            const isUrdu = book.language === 'ur';
            const badge = resolveBookVerificationBadge(book, {
              manifestSignatureVerified,
            });
            return (
              <button
                key={`${book.book_id}::${book.edition_id}`}
                type="button"
                role="option"
                aria-selected={active}
                data-testid="book-chooser-option"
                onMouseEnter={() => setActiveIndex(idx)}
                onClick={() => openBook(book)}
                className="mk-focusable"
                style={{
                  width: '100%',
                  textAlign: 'right',
                  padding: '10px 12px',
                  borderRadius: 'var(--mk-radius-sm)',
                  border: active
                    ? '1px solid var(--mk-accent)'
                    : '1px solid var(--mk-border)',
                  backgroundColor: active
                    ? 'var(--mk-accent-soft)'
                    : 'var(--mk-surface)',
                  color: 'var(--mk-text-primary)',
                  cursor: 'pointer',
                  display: 'flex',
                  flexWrap: 'wrap',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  gap: 8,
                }}
              >
                <span style={{ display: 'grid', gap: 2 }}>
                  <span
                    style={{
                      fontFamily: isUrdu
                        ? 'var(--mk-font-urdu)'
                        : 'var(--mk-font-arabic-reading)',
                      fontSize: 17,
                      lineHeight: isUrdu ? 2 : 1.75,
                    }}
                  >
                    {book.title}
                  </span>
                  {(book.author_name || book.category_name) && (
                    <span className="mk-book-card__meta" style={{ fontSize: 12 }}>
                      {[book.author_name, book.category_name]
                        .filter((v): v is string => Boolean(v && v.trim()))
                        .join(' · ')}
                    </span>
                  )}
                </span>
                <span style={{ display: 'inline-flex', gap: 6, alignItems: 'center' }}>
                  <Badge variant="neutral">
                    {formatLanguageLabelUr(book.language)}
                  </Badge>
                  <Badge variant={badge.variant} data-testid="book-verification-badge">
                    {badge.labelUr}
                  </Badge>
                </span>
              </button>
            );
          })}
        </div>

        {selectedBook && selectedBadge && (
          <div
            data-testid="book-chooser-preview"
            style={{
              padding: 12,
              borderRadius: 'var(--mk-radius-md)',
              backgroundColor: 'var(--mk-footnote-bg)',
              border: '1px solid var(--mk-border)',
              display: 'grid',
              gap: 8,
            }}
          >
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 8,
              }}
            >
              <span className="mk-book-card__meta">
                {`مصنف: ${formatMetadataField(selectedBook.author_name)} · زمرہ: ${formatMetadataField(selectedBook.category_name)}`}
              </span>
              <span
                className="mk-btn mk-btn--primary mk-btn--sm"
                onClick={() => openBook(selectedBook)}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') openBook(selectedBook);
                }}
              >
                <BookOpen size={14} />
                <span>کھولیں</span>
              </span>
            </div>
            <div
              style={{
                display: 'flex',
                flexWrap: 'wrap',
                alignItems: 'center',
                gap: 8,
              }}
            >
              <span className="mk-book-card__meta">
                {formatBookTypeLabel(selectedBook.book_format)}
                {selectedBook.page_count != null
                  ? ` · ${selectedBook.page_count} صفحات`
                  : ''}
                {selectedBook.publisher_name
                  ? ` · ${selectedBook.publisher_name}`
                  : ''}
                {selectedBook.edition_label
                  ? ` · ${selectedBook.edition_label}`
                  : ''}
              </span>
              <Badge variant={selectedBadge.variant}>
                <ShieldCheck size={12} aria-hidden="true" />
                <span>{selectedBadge.labelUr}</span>
              </Badge>
            </div>
            {selectedBook.excerpt && (
              <p
                className={`mk-book-card__excerpt ${
                  selectedBook.language === 'ur'
                    ? 'mk-book-card__excerpt--ur'
                    : 'mk-book-card__excerpt--ar'
                }`}
              >
                {selectedBook.excerpt}
              </p>
            )}
          </div>
        )}
      </div>
    </Modal>
  );
}
