export interface RecentReadEntry {
  bookId: string;
  editionId: string;
  volumeNo: number;
  pageNo: number;
  updatedAt: number;
}

export const RECENT_READS_STORAGE_KEY = 'mk_web_recent_reads_v1';
export const FAVORITES_STORAGE_KEY = 'mk_web_favorites_v1';
export const MAX_RECENT_READS = 12;

export function makeBookShelfKey(bookId: string, editionId: string): string {
  return `${bookId}::${editionId}`;
}

export function readRecentReads(
  storage?: Pick<Storage, 'getItem'> | null,
): RecentReadEntry[] {
  try {
    const raw = storage?.getItem(RECENT_READS_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter(
        (item): item is RecentReadEntry =>
          item &&
          typeof item.bookId === 'string' &&
          typeof item.editionId === 'string' &&
          typeof item.volumeNo === 'number' &&
          item.volumeNo >= 1 &&
          typeof item.pageNo === 'number' &&
          item.pageNo >= 1 &&
          typeof item.updatedAt === 'number',
      )
      .sort((a, b) => b.updatedAt - a.updatedAt)
      .slice(0, MAX_RECENT_READS);
  } catch {
    return [];
  }
}

export function recordRecentRead(
  entry: Omit<RecentReadEntry, 'updatedAt'> & { updatedAt?: number },
  storage?: Pick<Storage, 'getItem' | 'setItem'> | null,
): RecentReadEntry[] {
  const nextItem: RecentReadEntry = {
    bookId: entry.bookId,
    editionId: entry.editionId,
    volumeNo: Math.max(1, Math.floor(entry.volumeNo)),
    pageNo: Math.max(1, Math.floor(entry.pageNo)),
    updatedAt: entry.updatedAt ?? Date.now(),
  };
  const key = makeBookShelfKey(nextItem.bookId, nextItem.editionId);
  const existing = readRecentReads(storage).filter(
    (item) => makeBookShelfKey(item.bookId, item.editionId) !== key,
  );
  const next = [nextItem, ...existing].slice(0, MAX_RECENT_READS);
  try {
    storage?.setItem(RECENT_READS_STORAGE_KEY, JSON.stringify(next));
  } catch {
    // Ignore storage errors in restricted browsing contexts.
  }
  return next;
}

export function readFavoriteKeys(
  storage?: Pick<Storage, 'getItem'> | null,
): string[] {
  try {
    const raw = storage?.getItem(FAVORITES_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed.filter((k): k is string => typeof k === 'string' && k.includes('::'));
  } catch {
    return [];
  }
}

export function toggleFavoriteKey(
  bookId: string,
  editionId: string,
  storage?: Pick<Storage, 'getItem' | 'setItem'> | null,
): string[] {
  const key = makeBookShelfKey(bookId, editionId);
  const current = readFavoriteKeys(storage);
  const exists = current.includes(key);
  const next = exists ? current.filter((k) => k !== key) : [key, ...current];
  try {
    storage?.setItem(FAVORITES_STORAGE_KEY, JSON.stringify(next));
  } catch {
    // Ignore storage errors in restricted browsing contexts.
  }
  return next;
}
