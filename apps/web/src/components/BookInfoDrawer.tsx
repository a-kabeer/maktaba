'use client';

import React from 'react';
import Link from 'next/link';
import { BookOpen, ShieldCheck } from 'lucide-react';
import type { WebCatalogBookMetadata } from '../lib/api';
import { buildBookDeepLink, formatBookTypeLabel } from '../lib/reader';
import { formatLanguageLabelUr } from '../lib/libraryFilters';
import {
  formatMetadataField,
  resolveBookVerificationBadge,
} from '../lib/bookChooser';
import { Badge, Drawer } from './ui';

export interface BookInfoDrawerProps {
  book: WebCatalogBookMetadata | null;
  open: boolean;
  onClose: () => void;
  /**
   * Authoritative signed-manifest verification state. Defaults fail-closed to false
   * so unverified catalog payloads never render a print-verified badge.
   */
  manifestSignatureVerified?: boolean;
}

/**
 * Shamila-inspired `بطاقة الكتاب` (Book Card) slide-over drawer.
 */
export function BookInfoDrawer({
  book,
  open,
  onClose,
  manifestSignatureVerified = false,
}: BookInfoDrawerProps) {
  if (!book) return null;
  const isUrdu = book.language === 'ur';
  const href = buildBookDeepLink(book.book_id, 1, 1, book.edition_id);
  const badge = resolveBookVerificationBadge(book, {
    manifestSignatureVerified,
  });

  return (
    <Drawer open={open} onClose={onClose} title="کتاب کا تعارف" side="start">
      <div
        dir="rtl"
        data-testid="book-info-drawer"
        style={{ display: 'grid', gap: 16 }}
      >
        <div style={{ display: 'grid', gap: 8 }}>
          <h3
            style={{
              margin: 0,
              fontFamily: isUrdu
                ? 'var(--mk-font-urdu)'
                : 'var(--mk-font-arabic-reading)',
              fontSize: 22,
              lineHeight: isUrdu ? 2 : 1.75,
            }}
          >
            {book.title}
          </h3>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
            <Badge variant="neutral">
              {formatLanguageLabelUr(book.language)}
            </Badge>
            <Badge variant="neutral">
              {formatBookTypeLabel(book.book_format)}
            </Badge>
            <Badge variant={badge.variant} data-testid="drawer-verification-badge">
              <ShieldCheck size={12} aria-hidden="true" />
              <span>{badge.labelUr}</span>
            </Badge>
          </div>
        </div>

        <dl
          data-testid="drawer-metadata-list"
          style={{
            margin: 0,
            display: 'grid',
            gridTemplateColumns: 'auto 1fr',
            gap: '8px 14px',
            padding: 12,
            borderRadius: 'var(--mk-radius-md)',
            backgroundColor: 'var(--mk-footnote-bg)',
            fontFamily: 'var(--mk-font-arabic-ui)',
            fontSize: 13,
          }}
        >
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>مصنف</dt>
          <dd style={{ margin: 0 }}>{formatMetadataField(book.author_name)}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>زمرہ</dt>
          <dd style={{ margin: 0 }}>{formatMetadataField(book.category_name)}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>ناشر</dt>
          <dd style={{ margin: 0 }}>{formatMetadataField(book.publisher_name)}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>طباعت</dt>
          <dd style={{ margin: 0 }}>{formatMetadataField(book.edition_label)}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>توثیق</dt>
          <dd style={{ margin: 0 }}>{badge.labelUr}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>جلدیں</dt>
          <dd style={{ margin: 0 }}>{book.volume_count}</dd>
          <dt style={{ color: 'var(--mk-text-secondary)', fontWeight: 600 }}>صفحات</dt>
          <dd style={{ margin: 0 }}>{book.page_count ?? '—'}</dd>
        </dl>

        {book.excerpt && (
          <div style={{ display: 'grid', gap: 6 }}>
            <span className="mk-book-card__meta" style={{ fontWeight: 700 }}>
              ابتدائی اقتباس
            </span>
            <p
              style={{
                margin: 0,
                fontFamily: isUrdu
                  ? 'var(--mk-font-urdu)'
                  : 'var(--mk-font-arabic-reading)',
                fontSize: 18,
                lineHeight: isUrdu ? 2.1 : 1.85,
              }}
            >
              {book.excerpt}
            </p>
          </div>
        )}

        <Link
          href={href}
          onClick={onClose}
          className="mk-btn mk-btn--primary mk-btn--md"
          style={{ justifyContent: 'center' }}
        >
          <BookOpen size={15} />
          <span>مطالعہ کھولیں</span>
        </Link>
      </div>
    </Drawer>
  );
}
