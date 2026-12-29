export type SyncEntityType =
  | 'bookmark'
  | 'note'
  | 'highlight'
  | 'reading_progress'
  | 'reading_session'
  | 'ignored_book'
  | 'collection'
  | 'library_item';

export interface AuthStorageLike {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem?(key: string): void;
}

export interface AuthSession {
  userId: string;
  email: string;
  deviceId: string;
  accessToken: string;
  refreshToken: string;
  expiresAtIso: string;
}

export interface OtpRequestResult {
  accepted: boolean;
  cooldownSeconds: number;
}

export interface SyncOperationPayload {
  op_id: string;
  entity_type: string;
  entity_id: string;
  op_type: 'upsert' | 'delete';
  payload?: Record<string, unknown> | null;
  client_updated_at: string;
}

export interface SyncConflictRecord {
  op_id: string;
  entity_type: SyncEntityType;
  entity_id: string;
  reason: string;
  server_payload?: Record<string, unknown> | null;
}

export interface SyncPushResult {
  acceptedIds: string[];
  conflicts: SyncConflictRecord[];
  newCursor: string;
  serverTimeUtc: string;
}

export interface SyncPullOperation {
  op_id: string;
  entity_type: SyncEntityType;
  entity_id: string;
  op_type: 'upsert' | 'delete';
  payload?: Record<string, unknown> | null;
  updated_at: string;
}

export interface SyncPullResult {
  operations: SyncPullOperation[];
  nextCursor: string;
  hasMore: boolean;
  serverTimeUtc: string;
}

export interface SnapshotInitResult {
  snapshotId: string;
  nextPageToken: string | null;
  serverCursor: string;
  totalItems: number;
}

export interface SnapshotItemRecord {
  entity_type: SyncEntityType;
  entity_id: string;
  payload: Record<string, unknown>;
  updated_at: string;
  deleted_at?: string | null;
}

export interface SnapshotPageResult {
  items: SnapshotItemRecord[];
  nextPageToken: string | null;
  hasMore: boolean;
  serverCursor: string;
}

export interface DeviceRecord {
  device_id: string;
  device_name: string;
  platform: string;
  last_seen_at?: string | null;
  revoked_at?: string | null;
  is_current?: boolean;
}

export type AccountExportStatus = 'queued' | 'ready' | 'failed' | 'expired';

export interface AccountExportRecord {
  export_id: string;
  status: AccountExportStatus;
  download_url: string | null;
  expires_at: string | null;
}

export interface AccountPreferences {
  sync_annotations_enabled: boolean;
  sync_history_enabled: boolean;
  remember_downloads_enabled: boolean;
  wifi_only_default: boolean;
  auto_download_enabled: boolean;
  preferred_restore_format: 'unicode' | 'pdf' | 'both';
}

export type AuthSyncErrorCode =
  | 'TOKEN_EXPIRED'
  | 'DEVICE_REVOKED'
  | 'ACCOUNT_DELETED'
  | 'REAUTH_REQUIRED'
  | 'RESYNC_REQUIRED'
  | 'UNAUTHORIZED'
  | 'INVALID_OTP'
  | 'RATE_LIMITED'
  | 'NETWORK_ERROR'
  | 'API_ERROR';

export class AuthSyncApiError extends Error {
  readonly status: number;
  readonly code: AuthSyncErrorCode;

  constructor(status: number, code: AuthSyncErrorCode, message: string) {
    super(message);
    this.name = 'AuthSyncApiError';
    this.status = status;
    this.code = code;
  }
}

export type FetchLike = (
  input: string,
  init?: {
    method?: string;
    headers?: Record<string, string>;
    body?: string;
  },
) => Promise<{
  ok: boolean;
  status: number;
  json(): Promise<unknown>;
  text?(): Promise<string>;
}>;

export interface DesktopAuthSyncClientOptions {
  baseUrl?: string;
  fetchFn?: FetchLike;
  storage?: AuthStorageLike | null;
  deviceName?: string;
  nowMs?: () => number;
}

const AUTH_SESSION_STORAGE_KEY = 'mk_desktop_auth_session_v1';
const DEVICE_ID_STORAGE_KEY = 'mk_desktop_device_id_v1';
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function generateUuidV4(): string {
  if (typeof globalThis.crypto?.randomUUID === 'function') {
    return globalThis.crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = Math.floor(Math.random() * 16);
    const v = c === 'x' ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}

const PLURAL_TO_SINGULAR_ENTITY_MAP: Record<string, SyncEntityType> = {
  bookmark: 'bookmark',
  bookmarks: 'bookmark',
  note: 'note',
  notes: 'note',
  highlight: 'highlight',
  highlights: 'highlight',
  reading_progress: 'reading_progress',
  reading_progresses: 'reading_progress',
  reading_session: 'reading_session',
  reading_sessions: 'reading_session',
  ignored_book: 'ignored_book',
  ignored_books: 'ignored_book',
  collection: 'collection',
  collections: 'collection',
  library_item: 'library_item',
  library_items: 'library_item',
};

/**
 * Normalizes plural or singular client entity names to the canonical singular
 * OpenAPI `SyncEntityType` required by Go API `validSyncEntityTypeSet`.
 */
export function normalizeSyncEntityType(raw: string): SyncEntityType {
  const key = raw.trim().toLowerCase();
  const mapped = PLURAL_TO_SINGULAR_ENTITY_MAP[key];
  if (!mapped) {
    throw new Error(`Unsupported sync entity type: ${raw}`);
  }
  return mapped;
}

function resolveDefaultBaseUrl(): string {
  try {
    const meta = import.meta as unknown as { env?: Record<string, string | undefined> };
    const configured = meta?.env?.VITE_API_BASE_URL;
    if (configured && configured.trim()) {
      return configured.replace(/\/+$/, '');
    }
  } catch {
    // Ignore when executed in non-Vite Node test runtime.
  }
  return 'http://localhost:8082';
}

function resolveStorage(storage?: AuthStorageLike | null): AuthStorageLike | null {
  if (storage !== undefined) return storage;
  try {
    return globalThis.localStorage ?? null;
  } catch {
    return null;
  }
}

function parseErrorCode(status: number, body: unknown): { code: AuthSyncErrorCode; message: string } {
  const obj = body && typeof body === 'object' ? (body as Record<string, unknown>) : {};
  const rawCode = String(obj.code ?? obj.error_code ?? obj.error ?? '').toUpperCase();
  const rawMessage =
    typeof obj.message === 'string' && obj.message.trim()
      ? obj.message
      : `Request failed with HTTP ${status}`;

  if (status === 410 || rawCode === 'RESYNC_REQUIRED') {
    return { code: 'RESYNC_REQUIRED', message: rawMessage };
  }
  if (status === 403 && rawCode === 'REAUTH_REQUIRED') {
    return { code: 'REAUTH_REQUIRED', message: rawMessage };
  }
  if (status === 401 && rawCode === 'DEVICE_REVOKED') {
    return { code: 'DEVICE_REVOKED', message: rawMessage };
  }
  if (status === 401 && rawCode === 'ACCOUNT_DELETED') {
    return { code: 'ACCOUNT_DELETED', message: rawMessage };
  }
  if (status === 401 && rawCode === 'TOKEN_EXPIRED') {
    return { code: 'TOKEN_EXPIRED', message: rawMessage };
  }
  if (status === 401) {
    return { code: 'UNAUTHORIZED', message: rawMessage };
  }
  if (status === 429 || rawCode === 'RATE_LIMITED') {
    return { code: 'RATE_LIMITED', message: rawMessage };
  }
  if (rawCode === 'INVALID_OTP') {
    return { code: 'INVALID_OTP', message: rawMessage };
  }
  return { code: 'API_ERROR', message: rawMessage };
}

function parseExportStatus(raw: unknown): AccountExportStatus {
  if (raw === 'ready' || raw === 'failed' || raw === 'expired') {
    return raw;
  }
  return 'queued';
}

async function safeParseJson(res: { json(): Promise<unknown>; text?(): Promise<string> }): Promise<unknown> {
  try {
    return await res.json();
  } catch {
    return {};
  }
}

export class DesktopAuthSyncClient {
  private readonly baseUrl: string;
  private readonly fetchFn: FetchLike;
  private readonly storage: AuthStorageLike | null;
  private readonly deviceName: string;
  private readonly nowMs: () => number;
  private session: AuthSession | null = null;
  private cachedDeviceId: string | null = null;

  constructor(options: DesktopAuthSyncClientOptions = {}) {
    this.baseUrl = (options.baseUrl ?? resolveDefaultBaseUrl()).replace(/\/+$/, '');
    this.fetchFn =
      options.fetchFn ??
      ((url, init) => globalThis.fetch(url, init) as ReturnType<FetchLike>);
    this.storage = resolveStorage(options.storage);
    this.deviceName = options.deviceName ?? 'Maktabatul Kabeer Desktop';
    this.nowMs = options.nowMs ?? (() => Date.now());
    this.session = this.loadPersistedSession();
  }

  getSession(): AuthSession | null {
    return this.session;
  }

  getOrCreateDeviceId(): string {
    if (this.session?.deviceId && UUID_PATTERN.test(this.session.deviceId)) {
      this.cachedDeviceId = this.session.deviceId;
      return this.session.deviceId;
    }
    if (this.cachedDeviceId) {
      return this.cachedDeviceId;
    }
    if (this.storage) {
      try {
        const stored = this.storage.getItem(DEVICE_ID_STORAGE_KEY)?.trim();
        if (stored && UUID_PATTERN.test(stored)) {
          this.cachedDeviceId = stored;
          return stored;
        }
      } catch {
        // Ignore restricted storage errors.
      }
    }
    const next = generateUuidV4();
    this.cachedDeviceId = next;
    if (this.storage) {
      try {
        this.storage.setItem(DEVICE_ID_STORAGE_KEY, next);
      } catch {
        // Ignore restricted storage errors.
      }
    }
    return next;
  }

  clearSession(): void {
    this.session = null;
    if (!this.storage) return;
    try {
      if (typeof this.storage.removeItem === 'function') {
        this.storage.removeItem(AUTH_SESSION_STORAGE_KEY);
      } else {
        this.storage.setItem(AUTH_SESSION_STORAGE_KEY, '');
      }
    } catch {
      // Ignore restricted storage errors.
    }
  }

  private persistSession(next: AuthSession): void {
    this.session = next;
    if (!this.storage) return;
    try {
      this.storage.setItem(AUTH_SESSION_STORAGE_KEY, JSON.stringify(next));
    } catch {
      // Ignore restricted storage errors.
    }
  }

  private loadPersistedSession(): AuthSession | null {
    if (!this.storage) return null;
    try {
      const raw = this.storage.getItem(AUTH_SESSION_STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Partial<AuthSession>;
      if (
        typeof parsed.userId === 'string' &&
        typeof parsed.email === 'string' &&
        typeof parsed.deviceId === 'string' &&
        typeof parsed.accessToken === 'string' &&
        typeof parsed.refreshToken === 'string' &&
        parsed.accessToken.length > 0
      ) {
        return {
          userId: parsed.userId,
          email: parsed.email,
          deviceId: parsed.deviceId,
          accessToken: parsed.accessToken,
          refreshToken: parsed.refreshToken,
          expiresAtIso: typeof parsed.expiresAtIso === 'string' ? parsed.expiresAtIso : '',
        };
      }
      return null;
    } catch {
      return null;
    }
  }

  private async requestJson(
    path: string,
    init: {
      method: string;
      body?: Record<string, unknown>;
      auth?: boolean;
      retriedAfterRefresh?: boolean;
    },
  ): Promise<{ status: number; data: unknown }> {
    const headers: Record<string, string> = {
      Accept: 'application/json',
    };
    if (init.body !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    if (init.auth) {
      if (!this.session?.accessToken) {
        throw new AuthSyncApiError(401, 'UNAUTHORIZED', 'Not signed in.');
      }
      headers.Authorization = `Bearer ${this.session.accessToken}`;
    }

    let response: Awaited<ReturnType<FetchLike>>;
    try {
      response = await this.fetchFn(`${this.baseUrl}${path}`, {
        method: init.method,
        headers,
        body: init.body !== undefined ? JSON.stringify(init.body) : undefined,
      });
    } catch (err) {
      throw new AuthSyncApiError(
        0,
        'NETWORK_ERROR',
        err instanceof Error ? err.message : 'Network error',
      );
    }

    if (response.status === 204) {
      return { status: 204, data: null };
    }

    const parsed = await safeParseJson(response);
    if (response.ok) {
      return { status: response.status, data: parsed };
    }

    const { code, message } = parseErrorCode(response.status, parsed);
    if (code === 'DEVICE_REVOKED') {
      this.clearSession();
      throw new AuthSyncApiError(401, 'DEVICE_REVOKED', message);
    }
    if (code === 'ACCOUNT_DELETED') {
      this.clearSession();
      throw new AuthSyncApiError(401, 'ACCOUNT_DELETED', message);
    }
    if (code === 'TOKEN_EXPIRED' && init.auth && !init.retriedAfterRefresh) {
      await this.refreshToken();
      return this.requestJson(path, { ...init, retriedAfterRefresh: true });
    }
    throw new AuthSyncApiError(response.status, code, message);
  }

  async requestOtp(email: string): Promise<OtpRequestResult> {
    const { data } = await this.requestJson('/api/v1/auth/otp/request', {
      method: 'POST',
      body: { email: email.trim().toLowerCase() },
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    return {
      accepted: obj.status === 'accepted' || obj.accepted !== false,
      cooldownSeconds: typeof obj.cooldown_seconds === 'number' ? obj.cooldown_seconds : 60,
    };
  }

  async verifyOtp(email: string, otp: string, deviceName?: string): Promise<AuthSession> {
    const cleanEmail = email.trim().toLowerCase();
    const deviceId = this.getOrCreateDeviceId();
    const { data } = await this.requestJson('/api/v1/auth/otp/verify', {
      method: 'POST',
      body: {
        email: cleanEmail,
        code: otp.trim(),
        device_id: deviceId,
        device_name: deviceName ?? this.deviceName,
        platform: 'desktop',
      },
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const expiresInSec =
      typeof obj.expires_in_seconds === 'number'
        ? obj.expires_in_seconds
        : typeof obj.expires_in_sec === 'number'
          ? obj.expires_in_sec
          : 900;
    const session: AuthSession = {
      userId: String(obj.user_id ?? ''),
      email: cleanEmail,
      deviceId: String(obj.device_id ?? deviceId),
      accessToken: String(obj.access_token ?? ''),
      refreshToken: String(obj.refresh_token ?? ''),
      expiresAtIso: new Date(this.nowMs() + expiresInSec * 1000).toISOString(),
    };
    if (!session.userId || !session.deviceId || !session.accessToken || !session.refreshToken) {
      throw new AuthSyncApiError(500, 'API_ERROR', 'Incomplete authentication response.');
    }
    this.persistSession(session);
    return session;
  }

  async refreshToken(): Promise<AuthSession> {
    const current = this.session;
    if (!current?.refreshToken || !current.deviceId) {
      this.clearSession();
      throw new AuthSyncApiError(401, 'UNAUTHORIZED', 'No refresh token available.');
    }
    const { data } = await this.requestJson('/api/v1/auth/token/refresh', {
      method: 'POST',
      body: {
        refresh_token: current.refreshToken,
        device_id: current.deviceId,
      },
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const expiresInSec =
      typeof obj.expires_in_seconds === 'number'
        ? obj.expires_in_seconds
        : typeof obj.expires_in_sec === 'number'
          ? obj.expires_in_sec
          : 900;
    const updated: AuthSession = {
      userId: String(obj.user_id ?? current.userId),
      email: current.email,
      deviceId: String(obj.device_id ?? current.deviceId),
      accessToken: String(obj.access_token ?? ''),
      refreshToken: String(obj.refresh_token ?? current.refreshToken),
      expiresAtIso: new Date(this.nowMs() + expiresInSec * 1000).toISOString(),
    };
    if (!updated.accessToken) {
      this.clearSession();
      throw new AuthSyncApiError(401, 'UNAUTHORIZED', 'Invalid token refresh response.');
    }
    this.persistSession(updated);
    return updated;
  }

  async logout(): Promise<void> {
    const current = this.session;
    if (current?.accessToken && current.deviceId) {
      try {
        await this.requestJson('/api/v1/auth/logout', {
          method: 'POST',
          auth: true,
          body: { device_id: current.deviceId },
        });
      } catch {
        // Always clear local session even if server logout fails offline.
      }
    }
    this.clearSession();
  }

  async pushSync(operations: SyncOperationPayload[]): Promise<SyncPushResult> {
    const current = this.session;
    if (!current) {
      throw new AuthSyncApiError(401, 'UNAUTHORIZED', 'Not signed in.');
    }
    const normalizedOps = operations.map((op) => ({
      ...op,
      entity_type: normalizeSyncEntityType(op.entity_type),
    }));

    const { data } = await this.requestJson('/api/v1/sync/push', {
      method: 'POST',
      auth: true,
      body: {
        device_id: current.deviceId,
        operations: normalizedOps,
      },
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const rawConflicts = Array.isArray(obj.conflicts) ? obj.conflicts : [];
    const conflicts: SyncConflictRecord[] = rawConflicts.map((item) => {
      const rec = (item ?? {}) as Record<string, unknown>;
      return {
        op_id: String(rec.op_id ?? ''),
        entity_type: normalizeSyncEntityType(String(rec.entity_type ?? 'note')),
        entity_id: String(rec.entity_id ?? ''),
        reason: String(rec.reason ?? 'conflict'),
        server_payload:
          rec.server_payload && typeof rec.server_payload === 'object'
            ? (rec.server_payload as Record<string, unknown>)
            : null,
      };
    });

    return {
      acceptedIds: Array.isArray(obj.accepted_ids) ? obj.accepted_ids.map(String) : [],
      conflicts,
      newCursor: String(obj.new_cursor ?? ''),
      serverTimeUtc: String(obj.server_time_utc ?? new Date(this.nowMs()).toISOString()),
    };
  }

  async pullSync(cursor: string | null, limit = 100): Promise<SyncPullResult> {
    const params = new URLSearchParams();
    if (cursor && cursor.trim()) {
      params.set('cursor', cursor.trim());
    }
    params.set('limit', String(limit));
    const { data } = await this.requestJson(`/api/v1/sync/pull?${params.toString()}`, {
      method: 'GET',
      auth: true,
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const rawOps = Array.isArray(obj.operations) ? obj.operations : [];
    const operations: SyncPullOperation[] = rawOps.map((item) => {
      const rec = (item ?? {}) as Record<string, unknown>;
      return {
        op_id: String(rec.op_id ?? ''),
        entity_type: normalizeSyncEntityType(String(rec.entity_type ?? 'note')),
        entity_id: String(rec.entity_id ?? ''),
        op_type: rec.op_type === 'delete' ? 'delete' : 'upsert',
        payload:
          rec.payload && typeof rec.payload === 'object'
            ? (rec.payload as Record<string, unknown>)
            : null,
        updated_at: String(rec.updated_at ?? new Date(this.nowMs()).toISOString()),
      };
    });

    return {
      operations,
      nextCursor: String(obj.next_cursor ?? cursor ?? ''),
      hasMore: Boolean(obj.has_more),
      serverTimeUtc: String(obj.server_time_utc ?? new Date(this.nowMs()).toISOString()),
    };
  }

  async initSnapshot(): Promise<SnapshotInitResult> {
    const current = this.session;
    if (!current) {
      throw new AuthSyncApiError(401, 'UNAUTHORIZED', 'Not signed in.');
    }
    const { data } = await this.requestJson('/api/v1/sync/snapshot/init', {
      method: 'POST',
      auth: true,
      body: { device_id: current.deviceId },
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    return {
      snapshotId: String(obj.snapshot_id ?? ''),
      nextPageToken:
        typeof obj.next_page_token === 'string' && obj.next_page_token.length > 0
          ? obj.next_page_token
          : null,
      serverCursor: String(obj.server_cursor ?? ''),
      totalItems: typeof obj.total_items === 'number' ? obj.total_items : 0,
    };
  }

  async fetchSnapshotPage(
    snapshotId: string,
    pageToken: string | null,
  ): Promise<SnapshotPageResult> {
    const params = new URLSearchParams();
    params.set('snapshot_id', snapshotId);
    if (pageToken) {
      params.set('page_token', pageToken);
    }
    const { data } = await this.requestJson(`/api/v1/sync/snapshot/page?${params.toString()}`, {
      method: 'GET',
      auth: true,
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const rawItems = Array.isArray(obj.items) ? obj.items : [];
    const items: SnapshotItemRecord[] = rawItems.map((item) => {
      const rec = (item ?? {}) as Record<string, unknown>;
      return {
        entity_type: normalizeSyncEntityType(String(rec.entity_type ?? 'note')),
        entity_id: String(rec.entity_id ?? ''),
        payload:
          rec.payload && typeof rec.payload === 'object'
            ? (rec.payload as Record<string, unknown>)
            : {},
        updated_at: String(rec.updated_at ?? new Date(this.nowMs()).toISOString()),
        deleted_at: typeof rec.deleted_at === 'string' ? rec.deleted_at : null,
      };
    });

    return {
      items,
      nextPageToken:
        typeof obj.next_page_token === 'string' && obj.next_page_token.length > 0
          ? obj.next_page_token
          : null,
      hasMore: Boolean(obj.has_more),
      serverCursor: String(obj.server_cursor ?? ''),
    };
  }

  async getPreferences(): Promise<AccountPreferences> {
    const { data } = await this.requestJson('/api/v1/account/preferences', {
      method: 'GET',
      auth: true,
    });
    return this.parsePreferences(data);
  }

  async updatePreferences(patch: Partial<AccountPreferences>): Promise<AccountPreferences> {
    const { data } = await this.requestJson('/api/v1/account/preferences', {
      method: 'PATCH',
      auth: true,
      body: patch as Record<string, unknown>,
    });
    return this.parsePreferences(data);
  }

  async listDevices(): Promise<DeviceRecord[]> {
    const { data } = await this.requestJson('/api/v1/account/devices', {
      method: 'GET',
      auth: true,
    });
    const obj = (data ?? {}) as Record<string, unknown>;
    const rawDevices = Array.isArray(obj.devices) ? obj.devices : [];
    const currentDeviceId = this.session?.deviceId ?? '';
    return rawDevices.map((item) => {
      const rec = (item ?? {}) as Record<string, unknown>;
      const id = String(rec.device_id ?? '');
      return {
        device_id: id,
        device_name: String(rec.device_name ?? id),
        platform: String(rec.platform ?? 'desktop'),
        last_seen_at: typeof rec.last_seen_at === 'string' ? rec.last_seen_at : null,
        revoked_at: typeof rec.revoked_at === 'string' ? rec.revoked_at : null,
        is_current: Boolean(rec.is_current ?? (id && id === currentDeviceId)),
      };
    });
  }

  async revokeDevice(deviceId: string): Promise<void> {
    await this.requestJson(`/api/v1/account/devices/${encodeURIComponent(deviceId)}/revoke`, {
      method: 'POST',
      auth: true,
    });
  }

  async createAccountExport(): Promise<AccountExportRecord> {
    const { data } = await this.requestJson('/api/v1/account/export', {
      method: 'POST',
      auth: true,
      body: {},
    });
    return this.parseExportRecord(data);
  }

  async getAccountExport(exportId: string): Promise<AccountExportRecord> {
    const { data } = await this.requestJson(
      `/api/v1/account/export/${encodeURIComponent(exportId)}`,
      {
        method: 'GET',
        auth: true,
      },
    );
    return this.parseExportRecord(data);
  }

  async deleteAccount(): Promise<void> {
    await this.requestJson('/api/v1/account', {
      method: 'DELETE',
      auth: true,
    });
    this.clearSession();
  }

  private parsePreferences(data: unknown): AccountPreferences {
    const rec = (data ?? {}) as Record<string, unknown>;
    const fmt = rec.preferred_restore_format;
    const preferredFormat: 'unicode' | 'pdf' | 'both' =
      fmt === 'pdf' || fmt === 'both' ? fmt : 'unicode';
    return {
      sync_annotations_enabled: typeof rec.sync_annotations_enabled === 'boolean' ? rec.sync_annotations_enabled : true,
      sync_history_enabled: typeof rec.sync_history_enabled === 'boolean' ? rec.sync_history_enabled : true,
      remember_downloads_enabled: typeof rec.remember_downloads_enabled === 'boolean' ? rec.remember_downloads_enabled : true,
      wifi_only_default: typeof rec.wifi_only_default === 'boolean' ? rec.wifi_only_default : true,
      auto_download_enabled: typeof rec.auto_download_enabled === 'boolean' ? rec.auto_download_enabled : false,
      preferred_restore_format: preferredFormat,
    };
  }

  private parseExportRecord(data: unknown): AccountExportRecord {
    const rec = (data ?? {}) as Record<string, unknown>;
    const rawUrl =
      typeof rec.download_url === 'string' && rec.download_url.trim()
        ? rec.download_url.trim()
        : null;
    const downloadUrl =
      rawUrl && rawUrl.startsWith('/') ? `${this.baseUrl}${rawUrl}` : rawUrl;
    return {
      export_id: String(rec.export_id ?? ''),
      status: parseExportStatus(rec.status),
      download_url: downloadUrl,
      expires_at:
        typeof rec.expires_at === 'string' && rec.expires_at.trim()
          ? rec.expires_at.trim()
          : null,
    };
  }
}
