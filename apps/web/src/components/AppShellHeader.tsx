'use client';

import React, { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useQuery } from '@tanstack/react-query';
import {
  BookMarked,
  BookOpen,
  Library,
  RefreshCw,
  Search,
  ShieldCheck,
  User,
} from 'lucide-react';
import { BookChooserModal } from './BookChooserModal';
import { getApiHealth } from '../lib/api';
import {
  WEB_THEME_PREFERENCE_OPTIONS,
  type WebThemePreference,
} from '../lib/theme';
import { buildWebSearchRouteUrl, type WebSearchMode } from '../lib/webSearch';
import { useTheme } from '../app/providers';
import { Badge, IconButton } from './ui';

export interface AppShellHeaderProps {
  activeNav: 'library' | 'search' | 'reader';
  accountLabel?: string;
  accountStatus?: 'guest' | 'signed_in' | 'revoked' | 'deleted';
  onOpenAccount?: () => void;
  initialSearchQuery?: string;
  trailingControls?: React.ReactNode;
}

/**
 * Persistent responsive RTL App Shell Toolbar shared across Home, Search, and Reader.
 * Browser-safe shortcuts only: `/` or `Ctrl/Cmd+K` focuses quick search; never hijacks
 * browser tabs/windows (`Ctrl+N`, `Ctrl+W`, `Ctrl+T`) or reload (`F5`).
 */
export function AppShellHeader({
  activeNav,
  accountLabel,
  accountStatus = 'guest',
  onOpenAccount,
  initialSearchQuery = '',
  trailingControls,
}: AppShellHeaderProps) {
  const router = useRouter();
  const { preference, setPreference } = useTheme();
  const inputRef = useRef<HTMLInputElement | null>(null);
  const [quickQuery, setQuickQuery] = useState(initialSearchQuery);
  const [quickMode, setQuickMode] = useState<WebSearchMode>('exact');
  const [chooserOpen, setChooserOpen] = useState(false);

  const health = useQuery({
    queryKey: ['web-api-health'],
    queryFn: getApiHealth,
    retry: 1,
    staleTime: 30_000,
  });

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const inEditable =
        target &&
        (target.tagName === 'INPUT' ||
          target.tagName === 'TEXTAREA' ||
          target.tagName === 'SELECT' ||
          target.isContentEditable);

      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        inputRef.current?.focus();
        inputRef.current?.select();
      } else if (e.key === 'F10') {
        e.preventDefault();
        setChooserOpen((prev) => !prev);
      } else if (!inEditable && e.key === '/') {
        e.preventDefault();
        inputRef.current?.focus();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);

  const handleQuickSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const trimmed = quickQuery.trim();
    if (!trimmed) {
      inputRef.current?.focus();
      return;
    }
    router.push(buildWebSearchRouteUrl({ query: trimmed, mode: quickMode }));
  };

  const isOnline = health.isSuccess && health.data.status === 'ok';

  return (
    <>
    <header className="mk-shell-header" dir="rtl">
      <div className="mk-shell-inner">
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 10 }}>
          <Link href="/" className="mk-shell-brand" aria-label="مکتبۃ الکبیر">
            <BookOpen size={22} color="var(--mk-accent)" />
            <span>مکتبۃ الکبیر</span>
          </Link>

          <nav className="mk-shell-nav" aria-label="بنیادی رہنمائی">
            <Link
              href="/"
              className={`mk-btn mk-btn--sm ${activeNav === 'library' ? 'mk-btn--primary' : 'mk-btn--ghost'}`}
            >
              <Library size={14} />
              <span>کتب خانہ</span>
            </Link>
            <Link
              href="/search"
              className={`mk-btn mk-btn--sm ${activeNav === 'search' ? 'mk-btn--primary' : 'mk-btn--ghost'}`}
            >
              <Search size={14} />
              <span>تلاش</span>
            </Link>
            <button
              type="button"
              onClick={() => setChooserOpen(true)}
              className="mk-btn mk-btn--sm mk-btn--ghost"
              title="کتاب منتخب کریں (F10)"
            >
              <BookMarked size={14} />
              <span>انتخاب</span>
            </button>
          </nav>
        </div>

        <form
          className="mk-shell-search"
          role="search"
          onSubmit={handleQuickSearchSubmit}
        >
          <Search size={15} color="var(--mk-text-secondary)" aria-hidden="true" />
          <input
            ref={inputRef}
            type="search"
            value={quickQuery}
            onChange={(e) => setQuickQuery(e.target.value)}
            placeholder="فوری تلاش… (Ctrl+K)"
            aria-label="فوری تلاش"
            className="mk-shell-search-input"
          />
          <select
            aria-label="تلاش کی نوعیت"
            value={quickMode}
            onChange={(e) => setQuickMode(e.target.value as WebSearchMode)}
            className="mk-shell-search-select"
          >
            <option value="exact">مطابق</option>
            <option value="broad">وسیع</option>
          </select>
        </form>

        <div className="mk-shell-actions">
          {trailingControls}

          <select
            aria-label="تھیم"
            value={preference}
            onChange={(e) => setPreference(e.target.value as WebThemePreference)}
            className="mk-shell-select"
          >
            {WEB_THEME_PREFERENCE_OPTIONS.map((option) => (
              <option key={option.id} value={option.id}>
                {option.labelUr}
              </option>
            ))}
          </select>

          {onOpenAccount && (
            <button
              type="button"
              onClick={onOpenAccount}
              className={`mk-btn mk-btn--sm ${
                accountStatus === 'signed_in'
                  ? 'mk-btn--primary'
                  : accountStatus === 'revoked'
                    ? 'mk-btn--danger'
                    : 'mk-btn--secondary'
              }`}
            >
              <User size={14} />
              <span>{accountLabel ?? 'اکاؤنٹ'}</span>
            </button>
          )}

          <Badge variant={isOnline ? 'verified' : 'neutral'}>
            <ShieldCheck size={12} aria-hidden="true" />
            <span>{isOnline ? 'آن لائن' : 'آف لائن'}</span>
          </Badge>

          <IconButton
            ariaLabel="رابطہ دوبارہ جانچیں"
            tooltip="رابطہ دوبارہ جانچیں"
            size="sm"
            onClick={() => void health.refetch()}
          >
            <RefreshCw size={14} />
          </IconButton>
        </div>
      </div>
    </header>
    <BookChooserModal open={chooserOpen} onClose={() => setChooserOpen(false)} />
    </>
  );
}
