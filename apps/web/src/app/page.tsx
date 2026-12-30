'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useQuery } from '@tanstack/react-query';
import { BookOpen, Check, Copy, Search, ShieldCheck, User } from 'lucide-react';
import {
  getApiHealth,
  getBookDetail,
  getCatalogBooks,
  getVerifiedCatalogManifest,
  type WebCatalogBookMetadata,
} from '../lib/api';
import { evaluateAmd02PrintVerification } from '../lib/amd02';
import { buildBookDeepLink, formatBookTypeLabel } from '../lib/reader';
import { buildWebSearchRouteUrl } from '../lib/webSearch';
import { WebAuthSyncClient } from '../lib/webAuthSyncClient';
import {
  WebAccountSyncController,
  type WebAccountStateSnapshot,
} from '../lib/webAccountState';
import {
  getWebUiStrings,
  readStoredWebUiLang,
  writeStoredWebUiLang,
  type WebUiLang,
} from '../lib/webUiStrings';
import { WebAccountSyncPanel } from '../components/WebAccountSyncPanel';

export default function HomePage() {
  const [query, setQuery] = useState('');
  const [selectedId, setSelectedId] = useState<string>('');
  const [copied, setCopied] = useState(false);
  const [accountOpen, setAccountOpen] = useState(false);
  const [uiLang, setUiLang] = useState<WebUiLang>('ur');

  useEffect(() => {
    setUiLang(readStoredWebUiLang());
  }, []);

  const handleChangeUiLang = (next: WebUiLang) => {
    setUiLang(next);
    writeStoredWebUiLang(next);
  };

  const accountController = useMemo(() => {
    let ctrlRef: WebAccountSyncController | null = null;
    const client = new WebAuthSyncClient({
      onDeviceRevoked: () => {
        ctrlRef?.handleDeviceRevoked();
      },
      onAccountDeleted: () => {
        ctrlRef?.handleAccountDeleted();
      },
    });
    const ctrl = new WebAccountSyncController(client);
    ctrlRef = ctrl;
    return ctrl;
  }, []);

  const [accountState, setAccountState] = useState<WebAccountStateSnapshot>(() =>
    accountController.getState(),
  );

  useEffect(() => {
    return accountController.subscribe(setAccountState);
  }, [accountController]);

  const uiStrings = getWebUiStrings(uiLang);

  const health = useQuery({
    queryKey: ['web-api-health'],
    queryFn: getApiHealth,
    retry: 1,
  });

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

  const metadataByKey = useMemo(() => {
    const map = new Map<string, WebCatalogBookMetadata>();
    for (const item of catalogBooksMeta.data?.books ?? []) {
      map.set(`${item.book_id}::${item.edition_id}`, item);
      if (!map.has(item.book_id)) {
        map.set(item.book_id, item);
      }
    }
    return map;
  }, [catalogBooksMeta.data]);

  const catalogBooks = catalog.data?.manifest.books ?? [];
  const manifestSignatureVerified = Boolean(catalog.data?.manifestSignatureVerified);

  const books = catalogBooks.filter((b) => {
    const q = query.trim().toLowerCase();
    if (!q) return true;
    const meta = metadataByKey.get(`${b.book_id}::${b.edition_id}`) ?? metadataByKey.get(b.book_id);
    return (
      b.book_id.toLowerCase().includes(q) ||
      (meta?.title.toLowerCase().includes(q) ?? false) ||
      (meta?.publisher_name?.toLowerCase().includes(q) ?? false) ||
      (meta?.language.toLowerCase().includes(q) ?? false)
    );
  });

  const activeBook = catalogBooks.find((b) => b.book_id === selectedId) ?? books[0];
  const activeCatalogMeta = activeBook
    ? (metadataByKey.get(`${activeBook.book_id}::${activeBook.edition_id}`) ??
      metadataByKey.get(activeBook.book_id))
    : undefined;

  const activeBookDetail = useQuery({
    queryKey: ['web-book-detail', activeBook?.book_id, activeBook?.edition_id],
    queryFn: () => getBookDetail(activeBook!.book_id, activeBook!.edition_id),
    enabled: Boolean(activeBook?.book_id && activeBook?.edition_id),
    retry: 1,
  });

  const activeMeta = {
    title: activeBookDetail.data?.title ?? activeCatalogMeta?.title ?? activeBook?.book_id ?? '',
    author:
      activeBookDetail.data?.publisher_name ??
      activeCatalogMeta?.publisher_name ??
      activeBookDetail.data?.edition_label ??
      activeCatalogMeta?.edition_label ??
      '',
    lang: (activeBookDetail.data?.language ?? activeCatalogMeta?.language ?? 'ur') as
      | 'ar'
      | 'ur'
      | 'en',
    excerpt: activeCatalogMeta?.excerpt ?? '',
    vol: 1,
    page: 1,
  };

  const activeAttestation = evaluateAmd02PrintVerification({
    manifestSignatureVerified,
    catalogIsPrintVerified: Boolean(activeBook?.is_print_verified),
    bookMetaIsPrintVerified: Boolean(activeBookDetail.data?.is_print_verified),
    catalogBookId: activeBook?.book_id,
    catalogEditionId: activeBook?.edition_id,
    bookMetaBookId: activeBookDetail.data?.book_id ?? null,
    bookMetaEditionId: activeBookDetail.data?.edition_id ?? null,
    editionLabel: activeBookDetail.data?.edition_label ?? null,
    publisherId: activeBookDetail.data?.publisher_id ?? null,
    sourceHash: activeBookDetail.data?.source_hash ?? null,
  });

  const activeVerified = activeAttestation.verified;
  const activeReaderHref = activeBook
    ? buildBookDeepLink(
        activeBook.book_id,
        activeMeta.vol,
        activeMeta.page,
        activeBook.edition_id,
      )
    : '/';

  const onlineSearchHref = buildWebSearchRouteUrl({ query });

  const copyHawala = async () => {
    const title = activeMeta.title;
    const authorPart = activeMeta.author ? ` (${activeMeta.author})` : '';
    const citation = `${activeMeta.excerpt} — ${title}${authorPart} ج ${activeMeta.vol} ص ${activeMeta.page}${activeVerified ? ' [موافق للمطبوع]' : ''}`;
    try {
      await navigator.clipboard.writeText(citation);
    } catch {
      // Clipboard may be unavailable in non-secure/headless contexts.
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  };

  const accountButtonLabel =
    accountState.status === 'signed_in'
      ? uiStrings.accountButtonSignedIn
      : accountState.status === 'revoked'
        ? uiStrings.accountButtonRevoked
        : accountState.status === 'deleted'
          ? uiStrings.accountButtonDeleted
          : uiStrings.accountButtonGuest;

  return (
    <div style={{ height: '100vh', overflowY: 'auto' }}>
      <main dir="rtl" style={{ maxWidth: 960, margin: '0 auto', padding: '40px 20px' }}>
        <header style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12, flexWrap: 'wrap', marginBottom: 24 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
            <BookOpen size={24} color="var(--mk-accent)" />
            <h1 style={{ margin: 0, fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 24 }}>مکتبۃ الکبیر</h1>
          </div>
          <div style={{ display: 'inline-flex', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
            <Link
              href={onlineSearchHref}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                padding: '6px 12px',
                borderRadius: 8,
                backgroundColor: 'var(--mk-accent)',
                color: '#FFFFFF',
                textDecoration: 'none',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              <Search size={15} />
              <span>آن لائن تلاش</span>
            </Link>
            <button
              type="button"
              onClick={() => setAccountOpen(true)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                padding: '6px 12px',
                borderRadius: 8,
                border:
                  accountState.status === 'revoked'
                    ? '1px solid #c62828'
                    : '1px solid var(--mk-accent)',
                backgroundColor:
                  accountState.status === 'signed_in'
                    ? 'var(--mk-accent)'
                    : 'var(--mk-footnote-bg)',
                color:
                  accountState.status === 'signed_in'
                    ? '#FFFFFF'
                    : accountState.status === 'revoked'
                      ? '#c62828'
                      : 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: uiStrings.uiFont,
                fontSize: 13,
              }}
            >
              <User size={15} />
              <span>{accountButtonLabel}</span>
            </button>
            <div
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 8,
                padding: '6px 12px',
                borderRadius: 8,
                backgroundColor: 'var(--mk-footnote-bg)',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 13,
              }}
            >
              <ShieldCheck size={16} color="var(--mk-accent)" />
              <span>{health.isSuccess && health.data.status === 'ok' ? 'آن لائن' : 'آف لائن'}</span>
            </div>
          </div>
        </header>

        <section style={{ marginBottom: 24 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 12, padding: '8px 12px', borderRadius: 8, backgroundColor: 'var(--mk-surface)' }}>
            <Search size={16} />
            <input
              type="search"
              placeholder="کتاب، مصنف یا زبان تلاش کریں…"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              style={{
                flex: 1,
                border: 'none',
                outline: 'none',
                backgroundColor: 'transparent',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 14,
              }}
            />
            <Link
              href={onlineSearchHref}
              style={{
                padding: '5px 10px',
                borderRadius: 6,
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-accent)',
                textDecoration: 'none',
                fontFamily: 'var(--mk-font-arabic-ui)',
                fontSize: 12,
                fontWeight: 600,
                whiteSpace: 'nowrap',
              }}
            >
              متن میں تلاش
            </Link>
          </div>

          {catalog.isLoading && (
            <p style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 13 }}>فہرست لوڈ ہو رہی ہے…</p>
          )}
          {catalog.isError && (
            <p style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 13, color: '#ef5350' }}>
              فہرست لوڈ نہ ہو سکی۔ براہِ کرم دوبارہ کوشش کریں۔
            </p>
          )}
          {!catalog.isLoading && !catalog.isError && books.length === 0 && (
            <p style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 13 }}>کوئی کتاب نہیں ملی۔</p>
          )}

          <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 8 }}>
            {books.map((b) => {
              const meta =
                metadataByKey.get(`${b.book_id}::${b.edition_id}`) ?? metadataByKey.get(b.book_id);
              const selected = b.book_id === activeBook?.book_id;
              const verified = selected && activeVerified;
              const bookHref = buildBookDeepLink(b.book_id, 1, 1, b.edition_id);
              const displayLang = meta?.language ?? 'ur';
              return (
                <li
                  key={b.book_id}
                  onClick={() => setSelectedId(b.book_id)}
                  style={{
                    padding: '10px 14px',
                    borderRadius: 8,
                    backgroundColor: 'var(--mk-surface)',
                    outline: selected ? '2px solid var(--mk-accent)' : 'none',
                    cursor: 'pointer',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    gap: 12,
                  }}
                >
                  <span style={{ fontFamily: displayLang === 'ur' ? 'var(--mk-font-urdu)' : 'var(--mk-font-arabic-reading)', fontSize: 18 }}>
                    {meta?.title ?? b.book_id}
                  </span>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 10, fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 12 }}>
                    <span>{formatBookTypeLabel(b.book_format)}</span>
                    <span>{verified ? 'موافق للمطبوع' : 'ترقيم رقمي'}</span>
                    <Link
                      href={bookHref}
                      onClick={(e) => e.stopPropagation()}
                      style={{
                        padding: '4px 10px',
                        borderRadius: 6,
                        backgroundColor: 'var(--mk-footnote-bg)',
                        color: 'var(--mk-accent)',
                        textDecoration: 'none',
                        fontWeight: 600,
                      }}
                    >
                      مطالعہ
                    </Link>
                  </span>
                </li>
              );
            })}
          </ul>
        </section>

        <section style={{ padding: 20, backgroundColor: 'var(--mk-surface)', borderRadius: 10 }}>
          <div style={{ display: 'flex', flexWrap: 'wrap', justifyContent: 'space-between', alignItems: 'center', gap: 12, marginBottom: 12 }}>
            <div>
              <strong style={{ fontFamily: activeMeta.lang === 'ur' ? 'var(--mk-font-urdu)' : 'var(--mk-font-arabic-reading)', fontSize: 20, display: 'block' }}>
                {activeBookDetail.data?.title ?? activeMeta.title}
              </strong>
              <span style={{ fontFamily: 'var(--mk-font-arabic-ui)', fontSize: 12, opacity: 0.8 }}>
                {activeMeta.author} · {activeAttestation.badgeLabelUr}
              </span>
            </div>
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
              <Link
                href={activeReaderHref}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '6px 12px',
                  borderRadius: 6,
                  backgroundColor: 'var(--mk-accent)',
                  color: '#FFFFFF',
                  textDecoration: 'none',
                  fontFamily: 'var(--mk-font-arabic-ui)',
                  fontSize: 12,
                }}
              >
                <BookOpen size={14} />
                <span>مطالعہ کھولیں</span>
              </Link>
              <button
                type="button"
                onClick={copyHawala}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '6px 12px',
                  borderRadius: 6,
                  border: '1px solid var(--mk-accent)',
                  backgroundColor: 'var(--mk-footnote-bg)',
                  cursor: 'pointer',
                  fontFamily: 'var(--mk-font-arabic-ui)',
                  fontSize: 12,
                }}
              >
                {copied ? <Check size={14} /> : <Copy size={14} />}
                <span>{copied ? 'کاپی ہو گیا' : 'حوالہ'}</span>
              </button>
            </div>
          </div>
          <p style={{ fontFamily: activeMeta.lang === 'ur' ? 'var(--mk-font-urdu)' : 'var(--mk-font-arabic-reading)', fontSize: 22, lineHeight: activeMeta.lang === 'ur' ? 2.1 : 1.8 }}>
            {activeMeta.excerpt}
          </p>
        </section>
      </main>

      <WebAccountSyncPanel
        open={accountOpen}
        onClose={() => setAccountOpen(false)}
        controller={accountController}
        state={accountState}
        lang={uiLang}
        onChangeLang={handleChangeUiLang}
      />
    </div>
  );
}
