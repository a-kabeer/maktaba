export interface TauriInternalsLike {
  invoke<T = unknown>(cmd: string, args?: Record<string, unknown>): Promise<T>;
}

export interface TauriWindowLike {
  __TAURI_INTERNALS__?: TauriInternalsLike;
}

export type DbKind = 'guest' | 'user';

export interface NativeSearchRequest {
  query: string;
  broad_mode?: boolean;
  book_ids_filter?: string[];
  print_verified_only?: boolean;
  limit?: number;
}

export interface NativeSearchHit {
  book_id: string;
  edition_id: string;
  passage_id: string;
  volume_no: number | null;
  printed_page_no: number | null;
  body_display: string;
  is_print_verified: boolean;
  score: number;
}

export interface NativeSearchResults {
  total_hits: number;
  hits: NativeSearchHit[];
}

export interface NativeBookmarkRecord {
  id: string;
  book_id: string;
  edition_id: string;
  passage_id: string | null;
  pdf_page_no: number | null;
  label: string | null;
  updated_at: string;
  deleted_at: string | null;
  sync_state: string;
}

export interface NativeNoteRecord {
  id: string;
  book_id: string;
  edition_id: string;
  passage_id: string | null;
  pdf_page_no: number | null;
  body_markdown: string;
  conflict_of_id: string | null;
  updated_at: string;
  deleted_at: string | null;
  sync_state: string;
}

export interface NativeReadingProgressRecord {
  book_id: string;
  edition_id: string;
  passage_id: string | null;
  pdf_page_no: number | null;
  active_mode: 'unicode' | 'pdf';
  scroll_ratio: number;
  device_id: string;
  updated_at: string;
  deleted_at: string | null;
  sync_state: string;
}

export interface NativeReadingSessionRecord {
  id: string;
  name: string;
  tabs_json: string;
  active_tab_idx: number;
  is_autosave: boolean;
  updated_at: string;
  deleted_at: string | null;
  sync_state: string;
}

export interface NativeIgnoredBookRecord {
  book_id: string;
  edition_id: string;
  updated_at: string;
  deleted_at: string | null;
  sync_state: string;
}

function resolveWindow(win?: TauriWindowLike): TauriWindowLike | undefined {
  if (win) return win;
  if (typeof globalThis !== 'undefined' && 'window' in globalThis) {
    return (globalThis as unknown as { window?: TauriWindowLike }).window;
  }
  return undefined;
}

/**
 * Returns true only when running inside the native Tauri 2 desktop shell.
 */
export function isTauriRuntime(win?: TauriWindowLike): boolean {
  const target = resolveWindow(win);
  return typeof target?.__TAURI_INTERNALS__?.invoke === 'function';
}

export async function invokeDesktopCommand<T>(
  cmd: string,
  args: Record<string, unknown> = {},
  win?: TauriWindowLike,
): Promise<T> {
  const target = resolveWindow(win);
  const invoke = target?.__TAURI_INTERNALS__?.invoke;
  if (typeof invoke !== 'function') {
    throw new Error(`Desktop native runtime unavailable for command: ${cmd}`);
  }
  return invoke<T>(cmd, args);
}

export async function initSearchEnginesNative(
  passageDir: string,
  dictDir: string,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>(
    'init_search_engines',
    { passageDir, dictDir },
    win,
  );
}

export async function searchPassagesNative(
  request: NativeSearchRequest,
  win?: TauriWindowLike,
): Promise<NativeSearchResults> {
  return invokeDesktopCommand<NativeSearchResults>(
    'search_passages',
    {
      request: {
        query: request.query,
        broad_mode: request.broad_mode ?? false,
        book_ids_filter: request.book_ids_filter ?? [],
        print_verified_only: request.print_verified_only ?? false,
        limit: request.limit ?? 20,
      },
    },
    win,
  );
}

export async function initUserStoreNative(
  dbPath: string,
  dbKind: DbKind,
  ownerUserId: string | null = null,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>(
    'init_user_store',
    { dbPath, dbKind, ownerUserId },
    win,
  );
}

export async function upsertBookmarkNative(
  record: NativeBookmarkRecord,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>('upsert_bookmark', { record }, win);
}

export async function listBookmarksNative(
  bookId: string | null = null,
  includeDeleted = false,
  win?: TauriWindowLike,
): Promise<NativeBookmarkRecord[]> {
  return invokeDesktopCommand<NativeBookmarkRecord[]>(
    'list_bookmarks',
    { bookId, includeDeleted },
    win,
  );
}

export async function softDeleteBookmarkNative(
  id: string,
  deletedAt: string,
  win?: TauriWindowLike,
): Promise<boolean> {
  return invokeDesktopCommand<boolean>(
    'soft_delete_bookmark',
    { id, deletedAt },
    win,
  );
}

export async function upsertNoteNative(
  record: NativeNoteRecord,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>('upsert_note', { record }, win);
}

export async function listNotesNative(
  bookId: string | null = null,
  includeDeleted = false,
  win?: TauriWindowLike,
): Promise<NativeNoteRecord[]> {
  return invokeDesktopCommand<NativeNoteRecord[]>(
    'list_notes',
    { bookId, includeDeleted },
    win,
  );
}

export async function softDeleteNoteNative(
  id: string,
  deletedAt: string,
  win?: TauriWindowLike,
): Promise<boolean> {
  return invokeDesktopCommand<boolean>(
    'soft_delete_note',
    { id, deletedAt },
    win,
  );
}

export async function upsertReadingProgressNative(
  record: NativeReadingProgressRecord,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>('upsert_reading_progress', { record }, win);
}

export async function getReadingProgressNative(
  bookId: string,
  editionId: string,
  win?: TauriWindowLike,
): Promise<NativeReadingProgressRecord | null> {
  return invokeDesktopCommand<NativeReadingProgressRecord | null>(
    'get_reading_progress',
    { bookId, editionId },
    win,
  );
}

export async function saveReadingSessionNative(
  record: NativeReadingSessionRecord,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>('save_reading_session', { record }, win);
}

export async function getLatestAutosaveSessionNative(
  win?: TauriWindowLike,
): Promise<NativeReadingSessionRecord | null> {
  return invokeDesktopCommand<NativeReadingSessionRecord | null>(
    'get_latest_autosave_session',
    {},
    win,
  );
}

export async function setIgnoredBookNative(
  bookId: string,
  editionId: string,
  ignored: boolean,
  timestamp: string,
  win?: TauriWindowLike,
): Promise<void> {
  await invokeDesktopCommand<void>(
    'set_ignored_book',
    { bookId, editionId, ignored, timestamp },
    win,
  );
}

export async function listIgnoredBooksNative(
  win?: TauriWindowLike,
): Promise<NativeIgnoredBookRecord[]> {
  return invokeDesktopCommand<NativeIgnoredBookRecord[]>(
    'list_ignored_books',
    {},
    win,
  );
}
