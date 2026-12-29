import type { BookRow } from './api';

export interface SearchResultLike {
  passage_id?: string;
  book_id?: string;
  title?: string;
  body_display?: string;
  snippet?: string;
}

export interface NotebookNoteLike {
  id: string;
  book_id: string;
  edition_id?: string;
  pdf_page_no?: number | null;
  body_markdown: string;
  updated_at?: string;
}

export interface NotebookExportOptions {
  notebookTitle?: string;
  lang?: 'ur' | 'ar' | 'en';
  exportedAtIso?: string;
}

/**
 * Pure filter helper for the F10 Instant Book Chooser (`MKB-6`).
 * Filters by title, author, bookId, and optional language filter.
 */
export function filterBooksForChooser(
  books: readonly BookRow[],
  query: string,
  langFilter: 'all' | 'ur' | 'ar' | 'en' = 'all',
): BookRow[] {
  const needle = query.trim().normalize('NFC').toLowerCase();
  return books.filter((book) => {
    if (langFilter !== 'all' && book.language !== langFilter) {
      return false;
    }
    if (!needle) {
      return true;
    }
    const haystack = `${book.title} ${book.author} ${book.bookId}`
      .normalize('NFC')
      .toLowerCase();
    return haystack.includes(needle);
  });
}

/**
 * Pure search-within-results filter (`MKB-13`).
 * Strictly uses NFC normalization without folding distinct Urdu/Arabic letters
 * (`ہ` U+06C1, `ھ` U+06BE, `ة` U+0629, `ے` U+06D2, `ں` U+06BA, `ۂ` U+06C2).
 */
export function filterSearchWithinResults<T extends SearchResultLike>(
  results: readonly T[],
  withinQuery: string,
): T[] {
  const needle = withinQuery.trim().normalize('NFC');
  if (!needle) {
    return [...results];
  }
  const needleLower = needle.toLowerCase();
  return results.filter((item) => {
    const text = `${item.title ?? ''} ${item.body_display ?? ''} ${item.snippet ?? ''}`
      .normalize('NFC')
      .toLowerCase();
    return text.includes(needleLower);
  });
}

/**
 * Exports Research Notebook notes (`مذکرات`, `MKB-15`) as clean Markdown.
 */
export function exportNotesAsMarkdown(
  notes: readonly NotebookNoteLike[],
  options: NotebookExportOptions = {},
): string {
  const title = options.notebookTitle?.trim() || 'مذکرات — مکتبۃ الکبیر';
  const exportedAt = options.exportedAtIso ?? new Date().toISOString();
  const lines: string[] = [
    `# ${title}`,
    '',
    `> برآمد شدہ: ${exportedAt}`,
    '',
  ];
  if (notes.length === 0) {
    lines.push('_کوئی تحریر موجود نہیں ہے۔_');
    return lines.join('\n');
  }
  for (const note of notes) {
    const pageSuffix =
      typeof note.pdf_page_no === 'number' && note.pdf_page_no > 0
        ? ` — ص ${note.pdf_page_no}`
        : '';
    lines.push(`## ${note.book_id}${pageSuffix}`);
    if (note.updated_at) {
      lines.push(`_${note.updated_at}_`);
      lines.push('');
    }
    lines.push(note.body_markdown.trim());
    lines.push('');
    lines.push('---');
    lines.push('');
  }
  return lines.join('\n').trimEnd() + '\n';
}

function escapeHtml(raw: string): string {
  return raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

/**
 * Exports Research Notebook notes (`مذکرات`, `MKB-15`) as a standalone RTL HTML
 * document using locked local typography (`Mehr Nastaliq Web` / `Amiri` / `Inter`)
 * with zero external CDNs and strict HTML escaping.
 */
export function exportNotesAsHtml(
  notes: readonly NotebookNoteLike[],
  options: NotebookExportOptions = {},
): string {
  const lang = options.lang ?? 'ur';
  const dir = lang === 'en' ? 'ltr' : 'rtl';
  const title = options.notebookTitle?.trim() || 'مذکرات — مکتبۃ الکبیر';
  const exportedAt = options.exportedAtIso ?? new Date().toISOString();
  const bodyFont =
    lang === 'ar'
      ? "'Amiri', 'Noto Sans Arabic', serif"
      : lang === 'en'
        ? "'Inter', sans-serif"
        : "'Mehr Nastaliq Web', 'Amiri', serif";

  const cards =
    notes.length === 0
      ? '<p class="empty">کوئی تحریر موجود نہیں ہے۔</p>'
      : notes
          .map((note) => {
            const pageLabel =
              typeof note.pdf_page_no === 'number' && note.pdf_page_no > 0
                ? ` — ص ${escapeHtml(String(note.pdf_page_no))}`
                : '';
            const updated = note.updated_at
              ? `<div class="meta">${escapeHtml(note.updated_at)}</div>`
              : '';
            const paragraphs = escapeHtml(note.body_markdown.trim()).replaceAll('\n', '<br />');
            return `<article class="note">
  <h2>${escapeHtml(note.book_id)}${pageLabel}</h2>
  ${updated}
  <div class="body">${paragraphs}</div>
</article>`;
          })
          .join('\n');

  return `<!doctype html>
<html lang="${escapeHtml(lang)}" dir="${dir}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(title)}</title>
  <style>
    body { font-family: ${bodyFont}; margin: 24px auto; max-width: 780px; padding: 0 16px; line-height: 2; background: #faf8f4; color: #1f1b16; }
    h1 { margin-bottom: 4px; }
    .exported { font-size: 0.85em; color: #6b6258; margin-bottom: 24px; }
    .note { background: #ffffff; border: 1px solid #e2ddd5; border-radius: 10px; padding: 14px 18px; margin-bottom: 14px; }
    .note h2 { margin: 0 0 4px; font-size: 1.05em; }
    .meta { font-size: 0.8em; color: #6b6258; margin-bottom: 8px; }
    .empty { color: #6b6258; }
  </style>
</head>
<body>
  <h1>${escapeHtml(title)}</h1>
  <div class="exported">${escapeHtml(exportedAt)}</div>
  ${cards}
</body>
</html>
`;
}
