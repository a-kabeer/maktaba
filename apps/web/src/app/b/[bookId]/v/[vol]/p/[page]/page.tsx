import React from 'react';
import Link from 'next/link';
import { parseBookRouteParams } from '../../../../../../../lib/reader';
import { WebReaderClient } from '../../../../../../../components/WebReaderClient';

interface BookReaderPageProps {
  params: Promise<{
    bookId: string;
    vol: string;
    page: string;
  }>;
  searchParams: Promise<{
    ed?: string | string[];
  }>;
}

export default async function BookReaderPage({
  params,
  searchParams,
}: BookReaderPageProps) {
  const resolvedParams = await params;
  const resolvedSearch = await searchParams;
  const parsed = parseBookRouteParams(resolvedParams);
  const rawEd = Array.isArray(resolvedSearch.ed)
    ? resolvedSearch.ed[0]
    : resolvedSearch.ed;

  if (!parsed.valid) {
    return (
      <main
        dir="rtl"
        style={{
          height: '100vh',
          overflowY: 'auto',
          padding: '48px 20px',
          maxWidth: 720,
          margin: '0 auto',
          fontFamily: 'var(--mk-font-arabic-ui)',
        }}
      >
        <h1 style={{ fontSize: 22, marginBottom: 12 }}>کتاب کا ربط درست نہیں</h1>
        <p style={{ color: 'var(--mk-text-secondary)', marginBottom: 20 }}>
          مطلوبہ کتاب کا شناختی نام درست نہیں ہے۔ براہِ کرم کتب خانے سے کتاب منتخب کریں۔
        </p>
        <Link
          href="/"
          style={{
            display: 'inline-block',
            padding: '10px 18px',
            borderRadius: 8,
            backgroundColor: 'var(--mk-accent)',
            color: '#FFFFFF',
            textDecoration: 'none',
          }}
        >
          کتب خانے پر واپس جائیں
        </Link>
      </main>
    );
  }

  return (
    <WebReaderClient
      bookId={parsed.bookId}
      volumeNo={parsed.volumeNo}
      pageNo={parsed.pageNo}
      initialEditionId={
        typeof rawEd === 'string' && rawEd.trim() ? rawEd.trim() : undefined
      }
    />
  );
}
