import type {
  NativeBookmarkRecord,
  NativeIgnoredBookRecord,
  NativeNoteRecord,
  NativeReadingProgressRecord,
  NativeReadingSessionRecord,
  TauriWindowLike,
} from './tauriBridge';

export interface StorageLike {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

export interface SessionTabCoord {
  book_id: string;
  edition_id: string;
  passage_id?: string | null;
  pdf_page_no?: number | null;
}

export interface DesktopLocalRepositoryOptions {
  win?: TauriWindowLike;
  storage?: StorageLike | null;
  dbPath?: string;
  deviceId?: string;
  nowIso?: () => string;
}

interface FallbackState {
  bookmarks: NativeBookmarkRecord[];
  notes: NativeNoteRecord[];
  progress: Record<string, NativeReadingProgressRecord>;
  sessions: NativeReadingSessionRecord[];
  ignoredBooks: Record<string, NativeIgnoredBookRecord>;
}

const FALLBACK_STORAGE_KEY = 'mk_desktop_guest_local_store_v1';
const AUTOSAVE_SESSION_ID = 'desktop-autosave-session';

function createEmptyFallbackState(): FallbackState {
  return {
    bookmarks: [],
    notes: [],
    progress: {},
    sessions: [],
    ignoredBooks: {},
  };
}

function generateId(prefix: string): string {
  const randomUuid = globalThis.crypto?.randomUUID?.();
  if (randomUuid) {
    return `${prefix}-${randomUuid}`;
  }
  return `${prefix}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
}

function resolveWindow(win?: TauriWindowLike): TauriWindowLike | undefined {
  if (win) return win;
  if (typeof globalThis !== 'undefined' && 'window' in globalThis) {
    return (globalThis as unknown as { window?: TauriWindowLike }).window;
  }
  return undefined;
}

function resolveStorage(storage?: StorageLike | null): StorageLike | null {
  if (storage !== undefined) return storage;
  try {
    return globalThis.localStorage ?? null;
  } catch {
    return null;
  }
}

/**
 * Unified local persistence layer for Desktop Wave 1.
 * Routes through the Tauri 2 Rust backend (`desktop-core`) when running inside
 * the native desktop shell, and falls back seamlessly to localStorage in browser mode.
 */
export class DesktopLocalRepository {
  private readonly win?: TauriWindowLike;
  private readonly storage: StorageLike | null;
  private readonly dbPath: string;
  private readonly deviceId: string;
  private readonly nowIso: () => string;
  private nativeInitPromise: Promise<void> | null = null;
  private memoryFallback: FallbackState = createEmptyFallbackState();

  constructor(options: DesktopLocalRepositoryOptions = {}) {
    this.win = options.win;
    this.storage = resolveStorage(options.storage);
    this.dbPath = options.dbPath ?? 'user_data_guest.db';
    this.deviceId = options.deviceId ?? 'desktop-local-device';
    this.nowIso = options.nowIso ?? (() => new Date().toISOString());
  }

  isNativeMode(): boolean {
    const target = resolveWindow(this.win);
    return typeof target?.__TAURI_INTERNALS__?.invoke === 'function';
  }

  private async invokeNative<T>(cmd: string, args: Record<string, unknown> = {}): Promise<T> {
    const target = resolveWindow(this.win);
    const invoke = target?.__TAURI_INTERNALS__?.invoke;
    if (typeof invoke !== 'function') {
      throw new Error(`Desktop native runtime unavailable for command: ${cmd}`);
    }
    return invoke<T>(cmd, args);
  }

  async ensureReady(): Promise<void> {
    if (!this.isNativeMode()) return;
    if (!this.nativeInitPromise) {
      this.nativeInitPromise = this.invokeNative<void>('init_user_store', {
        dbPath: this.dbPath,
        dbKind: 'guest',
        ownerUserId: null,
      }).catch((err) => {
        this.nativeInitPromise = null;
        throw err;
      });
    }
    await this.nativeInitPromise;
  }

  private loadFallback(): FallbackState {
    if (!this.storage) return this.memoryFallback;
    try {
      const raw = this.storage.getItem(FALLBACK_STORAGE_KEY);
      if (!raw) return createEmptyFallbackState();
      const parsed = JSON.parse(raw) as Partial<FallbackState>;
      return {
        bookmarks: Array.isArray(parsed.bookmarks) ? parsed.bookmarks : [],
        notes: Array.isArray(parsed.notes) ? parsed.notes : [],
        progress: parsed.progress && typeof parsed.progress === 'object' ? parsed.progress : {},
        sessions: Array.isArray(parsed.sessions) ? parsed.sessions : [],
        ignoredBooks:
          parsed.ignoredBooks && typeof parsed.ignoredBooks === 'object'
            ? parsed.ignoredBooks
            : {},
      };
    } catch {
      return createEmptyFallbackState();
    }
  }

  private saveFallback(state: FallbackState): void {
    this.memoryFallback = state;
    if (!this.storage) return;
    try {
      this.storage.setItem(FALLBACK_STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Ignore storage quota/access errors in restricted browser contexts.
    }
  }

  async listBookmarks(bookId: string | null = null): Promise<NativeBookmarkRecord[]> {
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<NativeBookmarkRecord[]>('list_bookmarks', {
        bookId,
        includeDeleted: false,
      });
    }
    const state = this.loadFallback();
    return state.bookmarks
      .filter((b) => b.deleted_at === null && (bookId === null || b.book_id === bookId))
      .sort((a, b) => b.updated_at.localeCompare(a.updated_at));
  }

  async saveBookmark(input: {
    id?: string;
    bookId: string;
    editionId: string;
    passageId?: string | null;
    pdfPageNo?: number | null;
    label?: string | null;
  }): Promise<NativeBookmarkRecord> {
    const record: NativeBookmarkRecord = {
      id: input.id ?? generateId('bm'),
      book_id: input.bookId,
      edition_id: input.editionId,
      passage_id: input.passageId ?? null,
      pdf_page_no: input.pdfPageNo ?? null,
      label: input.label ?? null,
      updated_at: this.nowIso(),
      deleted_at: null,
      sync_state: 'local_only',
    };

    if (this.isNativeMode()) {
      await this.ensureReady();
      await this.invokeNative<void>('upsert_bookmark', { record });
      return record;
    }

    const state = this.loadFallback();
    const idx = state.bookmarks.findIndex((b) => b.id === record.id);
    if (idx >= 0) {
      state.bookmarks[idx] = record;
    } else {
      state.bookmarks.push(record);
    }
    this.saveFallback(state);
    return record;
  }

  async deleteBookmark(id: string): Promise<boolean> {
    const deletedAt = this.nowIso();
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<boolean>('soft_delete_bookmark', { id, deletedAt });
    }
    const state = this.loadFallback();
    const item = state.bookmarks.find((b) => b.id === id);
    if (!item) return false;
    item.deleted_at = deletedAt;
    item.updated_at = deletedAt;
    this.saveFallback(state);
    return true;
  }

  async listNotes(bookId: string | null = null): Promise<NativeNoteRecord[]> {
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<NativeNoteRecord[]>('list_notes', {
        bookId,
        includeDeleted: false,
      });
    }
    const state = this.loadFallback();
    return state.notes
      .filter((n) => n.deleted_at === null && (bookId === null || n.book_id === bookId))
      .sort((a, b) => b.updated_at.localeCompare(a.updated_at));
  }

  async saveNote(input: {
    id?: string;
    bookId: string;
    editionId: string;
    passageId?: string | null;
    pdfPageNo?: number | null;
    bodyMarkdown: string;
  }): Promise<NativeNoteRecord> {
    const record: NativeNoteRecord = {
      id: input.id ?? generateId('note'),
      book_id: input.bookId,
      edition_id: input.editionId,
      passage_id: input.passageId ?? null,
      pdf_page_no: input.pdfPageNo ?? null,
      body_markdown: input.bodyMarkdown,
      conflict_of_id: null,
      updated_at: this.nowIso(),
      deleted_at: null,
      sync_state: 'local_only',
    };

    if (this.isNativeMode()) {
      await this.ensureReady();
      await this.invokeNative<void>('upsert_note', { record });
      return record;
    }

    const state = this.loadFallback();
    const idx = state.notes.findIndex((n) => n.id === record.id);
    if (idx >= 0) {
      state.notes[idx] = record;
    } else {
      state.notes.push(record);
    }
    this.saveFallback(state);
    return record;
  }

  async deleteNote(id: string): Promise<boolean> {
    const deletedAt = this.nowIso();
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<boolean>('soft_delete_note', { id, deletedAt });
    }
    const state = this.loadFallback();
    const item = state.notes.find((n) => n.id === id);
    if (!item) return false;
    item.deleted_at = deletedAt;
    item.updated_at = deletedAt;
    this.saveFallback(state);
    return true;
  }

  async saveReadingProgress(input: {
    bookId: string;
    editionId: string;
    passageId?: string | null;
    pdfPageNo?: number | null;
    activeMode?: 'unicode' | 'pdf';
    scrollRatio?: number;
  }): Promise<NativeReadingProgressRecord> {
    const clampedRatio = Math.min(1, Math.max(0, input.scrollRatio ?? 0));
    const record: NativeReadingProgressRecord = {
      book_id: input.bookId,
      edition_id: input.editionId,
      passage_id: input.passageId ?? null,
      pdf_page_no: input.pdfPageNo ?? null,
      active_mode: input.activeMode ?? 'unicode',
      scroll_ratio: clampedRatio,
      device_id: this.deviceId,
      updated_at: this.nowIso(),
      deleted_at: null,
      sync_state: 'local_only',
    };

    if (this.isNativeMode()) {
      await this.ensureReady();
      await this.invokeNative<void>('upsert_reading_progress', { record });
      return record;
    }

    const state = this.loadFallback();
    state.progress[`${record.book_id}::${record.edition_id}`] = record;
    this.saveFallback(state);
    return record;
  }

  async getReadingProgress(
    bookId: string,
    editionId: string,
  ): Promise<NativeReadingProgressRecord | null> {
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<NativeReadingProgressRecord | null>('get_reading_progress', {
        bookId,
        editionId,
      });
    }
    const state = this.loadFallback();
    const entry = state.progress[`${bookId}::${editionId}`];
    if (!entry || entry.deleted_at !== null) return null;
    return entry;
  }

  async saveAutosaveSession(
    tabs: SessionTabCoord[],
    activeTabIdx = 0,
  ): Promise<NativeReadingSessionRecord> {
    const safeIdx = tabs.length === 0 ? 0 : Math.min(Math.max(0, activeTabIdx), tabs.length - 1);
    const record: NativeReadingSessionRecord = {
      id: AUTOSAVE_SESSION_ID,
      name: 'خودکار محفوظ',
      tabs_json: JSON.stringify(tabs),
      active_tab_idx: safeIdx,
      is_autosave: true,
      updated_at: this.nowIso(),
      deleted_at: null,
      sync_state: 'local_only',
    };

    if (this.isNativeMode()) {
      await this.ensureReady();
      await this.invokeNative<void>('save_reading_session', { record });
      return record;
    }

    const state = this.loadFallback();
    const idx = state.sessions.findIndex((s) => s.id === record.id);
    if (idx >= 0) {
      state.sessions[idx] = record;
    } else {
      state.sessions.push(record);
    }
    this.saveFallback(state);
    return record;
  }

  async getLatestAutosaveSession(): Promise<{
    record: NativeReadingSessionRecord;
    tabs: SessionTabCoord[];
  } | null> {
    let record: NativeReadingSessionRecord | null = null;
    if (this.isNativeMode()) {
      await this.ensureReady();
      record = await this.invokeNative<NativeReadingSessionRecord | null>(
        'get_latest_autosave_session',
        {},
      );
    } else {
      const state = this.loadFallback();
      const autosaves = state.sessions
        .filter((s) => s.is_autosave && s.deleted_at === null)
        .sort((a, b) => b.updated_at.localeCompare(a.updated_at));
      record = autosaves[0] ?? null;
    }

    if (!record) return null;
    try {
      const parsed = JSON.parse(record.tabs_json) as unknown;
      const tabs = Array.isArray(parsed) ? (parsed as SessionTabCoord[]) : [];
      return { record, tabs };
    } catch {
      return null;
    }
  }

  async setIgnoredBook(bookId: string, editionId: string, ignored: boolean): Promise<void> {
    const timestamp = this.nowIso();
    if (this.isNativeMode()) {
      await this.ensureReady();
      await this.invokeNative<void>('set_ignored_book', {
        bookId,
        editionId,
        ignored,
        timestamp,
      });
      return;
    }
    const state = this.loadFallback();
    state.ignoredBooks[`${bookId}::${editionId}`] = {
      book_id: bookId,
      edition_id: editionId,
      updated_at: timestamp,
      deleted_at: ignored ? null : timestamp,
      sync_state: 'local_only',
    };
    this.saveFallback(state);
  }

  async listIgnoredBooks(): Promise<NativeIgnoredBookRecord[]> {
    if (this.isNativeMode()) {
      await this.ensureReady();
      return this.invokeNative<NativeIgnoredBookRecord[]>('list_ignored_books', {});
    }
    const state = this.loadFallback();
    return Object.values(state.ignoredBooks).filter((item) => item.deleted_at === null);
  }
}

export const desktopLocalRepo = new DesktopLocalRepository();
