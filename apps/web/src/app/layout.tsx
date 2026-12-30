import React from 'react';
import '../styles/theme_tokens.g.css';
import '../styles/global.css';
import '../styles/design_system.css';
import { THEME_BOOT_SCRIPT } from '../lib/theme';
import { Providers } from './providers';

export const metadata = {
  title: 'Maktabatul Kabeer',
  description: 'Offline-first bilingual Arabic & Urdu Islamic digital library.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ur" dir="rtl" data-theme="sepia" suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: THEME_BOOT_SCRIPT }} />
      </head>
      <body
        style={{
          margin: 0,
          backgroundColor: 'var(--mk-bg)',
          color: 'var(--mk-text-primary)',
          fontFamily: 'var(--mk-font-english)',
        }}
      >
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
