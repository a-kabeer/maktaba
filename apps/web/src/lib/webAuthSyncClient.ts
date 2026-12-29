export type WebSyncEntityType =
  | 'bookmark'
  | 'note'
  | 'highlight'
  | 'reading_progress'
  | 'workspace'
  | 'workspace_item'
  | 'search_scope'
  | 'reading_session'
  | 'ignored_book'
  | 'library_item';

const ENTITY_TYPE_ALIASES: Record<string, WebSyncEntityType> = {
  bookmark: 'bookmark',
  bookmarks: 'bookmark',
  note: 'note',
  notes: 'note',
  highlight: 'highlight',
  highlights: 'highlight',
  reading_progress: 'reading_progress',
  workspace: 'workspace',
  workspaces: 'workspace',
  research_workspace: 'workspace',
  research_workspaces: 'workspace',
  workspace_item: 'workspace_item',
  workspace_items: 'workspace_item',
  search_scope: 'search_scope',
  search_scopes: 'search_scope',
  reading_session: 'reading_session',
  reading_sessions: 'reading_session',
  ignored_book: 'ignored_book',
  ignored_books: 'ignored_book',
  library_item: 'library_item',
  library_items: 'library_item',
  user_library_item: 'library_item',
  user_library_items: 'library_item',
};

/**
 * Normalizes any legacy/plural entity type string to the canonical singular
 * OpenAPI `SyncEntityType` enum value. Returns `null` for unknown values.
 */
export function normalizeWebSyncEntityType(raw: string): WebSyncEntityType | null {
  const key = raw.trim().toLowerCase();
  return ENTITY_TYPE_ALIASES[key] ?? null;
}

export class WebApiError extends Error {
  readonly status: number;
  readonly code: string;

  constructor(status: number, code: string, message: string) {
    super(message);
    this.name = 'WebApiError';
    this.status = status;
    this.code = code;
  }
}

export interface WebAuthSession {
  userId: string;
  email: string;
  deviceId: string;
  deviceName: string;
  accessToken?: string;
  expiresInSeconds?: number;
}

export interface WebOtpRequestResponse {
  challengeId: string;
  expiresInSeconds: number;
  resendAfterSeconds: number;
}

export interface WebSyncChangeItem {
  revision: number;
  change_id: string;
  entity_type: string;
  entity_id: string;
  operation: 'upsert' | 'delete';
  payload: Record<string, unknown>;
  server_received_at?: string;
}

export interface WebSyncPullResponse {
  changes: WebSyncChangeItem[];
  next_cursor: number;
  has_more: boolean;
}

export interface WebSnapshotInitResponse {
  snapshot_revision: number;
  expires_at?: string;
}

export interface WebSnapshotPageItem {
  id: string;
  entity_type: string;
  entity_id: string;
  payload: Record<string, unknown>;
  revision?: number;
}

export interface WebSnapshotPageResponse {
  snapshot_revision: number;
  items: WebSnapshotPageItem[];
  next_after_id: string | null;
  has_more: boolean;
}

export interface WebAccountPreferences {
  sync_annotations_enabled: boolean;
  sync_history_enabled: boolean;
  remember_downloads_enabled: boolean;
  wifi_only_default: boolean;
  auto_download_enabled: boolean;
  preferred_restore_format: 'unicode' | 'pdf' | 'both';
}

export interface WebDeviceRecord {
  device_id: string;
  device_name: string;
  platform: string;
  device_class: string;
  app_version?: string;
  last_sync_at?: string | null;
  revoked_at?: string | null;
  is_current?: boolean;
}

export type WebAccountExportStatus = 'queued' | 'ready' | 'failed' | 'expired';

export interface WebAccountExportRecord {
  export_id: string;
  status: WebAccountExportStatus;
  download_url: string | null;
  expires_at: string | null;
}

export type WebFetchLike = (
  input: string,
  init?: RequestInit,
) => Promise<Response>;

export interface WebAuthSyncClientOptions {
  baseUrl?: string;
  fetchImpl?: WebFetchLike;
  onDeviceRevoked?: () => void;
  onAccountDeleted?: () => void;
}

function defaultBaseUrl(): string {
  if (typeof process !== 'undefined' && process.env?.NEXT_PUBLIC_API_BASE_URL) {
    return process.env.NEXT_PUBLIC_API_BASE_URL;
  }
  return 'http://localhost:8082';
}

function asRecord(value: unknown): Record<string, unknown> {
  if (value && typeof value === 'object' && !Array.isArray(value)) {
    return value as Record<string, unknown>;
  }
  return {};
}

function asString(value: unknown, fallback = ''): string {
  return typeof value === 'string' ? value : fallback;
}

function asNumber(value: unknown, fallback = 0): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

function asBoolean(value: unknown, fallback = false): boolean {
  return typeof value === 'boolean' ? value : fallback;
}

function parseExportStatus(raw: unknown): WebAccountExportStatus {
  if (raw === 'ready' || raw === 'failed' || raw === 'expired') {
    return raw;
  }
  return 'queued';
}

/**
 * Online-only Web Auth & Sync HTTP client.
 * Uses `credentials: 'include'` for Go-managed `HttpOnly; Secure; SameSite=Lax` cookies,
 * with optional in-memory Bearer token fallback. Refresh tokens are never stored in web storage.
 */
export class WebAuthSyncClient {
  private readonly baseUrl: string;
  private readonly fetchImpl: WebFetchLike;
  private readonly onDeviceRevoked?: () => void;
  private readonly onAccountDeleted?: () => void;
  private inMemoryAccessToken: string | null = null;
  private cachedDeviceId: string | null = null;

  constructor(options: WebAuthSyncClientOptions = {}) {
    this.baseUrl = (options.baseUrl ?? defaultBaseUrl()).replace(/\/+$/, '');
    this.fetchImpl = options.fetchImpl ?? ((url, init) => fetch(url, init));
    this.onDeviceRevoked = options.onDeviceRevoked;
    this.onAccountDeleted = options.onAccountDeleted;
  }

  getOrCreateDeviceId(): string {
    if (this.cachedDeviceId) {
      return this.cachedDeviceId;
    }
    const storageKey = 'mk_web_device_id_v1';
    try {
      const existing = globalThis.localStorage?.getItem(storageKey)?.trim();
      if (existing && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(existing)) {
        this.cachedDeviceId = existing;
        return existing;
      }
    } catch {
      // Ignore storage access errors in SSR or restricted browser contexts.
    }
    const uuid =
      typeof globalThis.crypto?.randomUUID === 'function'
        ? globalThis.crypto.randomUUID()
        : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
            const r = Math.floor(Math.random() * 16);
            const v = c === 'x' ? r : (r & 0x3) | 0x8;
            return v.toString(16);
          });
    this.cachedDeviceId = uuid;
    try {
      globalThis.localStorage?.setItem(storageKey, uuid);
    } catch {
      // Ignore storage access errors.
    }
    return uuid;
  }

  getAccessToken(): string | null {
    return this.inMemoryAccessToken;
  }

  setAccessToken(token: string | null): void {
    this.inMemoryAccessToken = token && token.trim() ? token.trim() : null;
  }

  clearMemorySession(): void {
    this.inMemoryAccessToken = null;
  }

  async requestOtp(email: string): Promise<WebOtpRequestResponse> {
    const data = await this.rawJsonRequest('/api/v1/auth/otp/request', {
      method: 'POST',
      body: JSON.stringify({ email: email.trim() }),
    });
    const rec = asRecord(data);
    // Go API returns {"status":"accepted"} without a challenge_id.
    const rawChallengeId = asString(rec.challenge_id);
    const accepted = rec.status === 'accepted' || rec.accepted !== false;
    return {
      challengeId: rawChallengeId || (accepted ? 'email-otp' : ''),
      expiresInSeconds: asNumber(rec.expires_in_seconds, 600),
      resendAfterSeconds: asNumber(rec.resend_after_seconds, 60),
    };
  }

  async verifyOtp(input: {
    challengeId?: string;
    email: string;
    code: string;
    deviceId?: string;
    deviceName?: string;
    appVersion?: string;
  }): Promise<WebAuthSession> {
    const deviceId = input.deviceId?.trim() || this.getOrCreateDeviceId();
    const payload: Record<string, unknown> = {
      email: input.email.trim(),
      code: input.code.trim(),
      device_id: deviceId,
      platform: 'web',
      device_class: 'web',
      device_name: input.deviceName?.trim() || 'Web Browser',
      app_version: input.appVersion ?? '1.0.0-web',
    };
    if (input.challengeId && input.challengeId !== 'email-otp') {
      payload.challenge_id = input.challengeId;
    }
    const data = await this.rawJsonRequest('/api/v1/auth/otp/verify', {
      method: 'POST',
      body: JSON.stringify(payload),
    });
    const rec = asRecord(data);
    const user = asRecord(rec.user);
    const device = asRecord(rec.device);
    const accessToken = asString(rec.access_token);
    if (accessToken) {
      this.inMemoryAccessToken = accessToken;
    }
    return {
      userId: asString(user.id ?? rec.user_id),
      email: asString(user.email ?? rec.email, input.email.trim()),
      deviceId: asString(device.id ?? rec.device_id),
      deviceName: asString(
        device.device_name ?? rec.device_name,
        input.deviceName?.trim() || 'Web Browser',
      ),
      accessToken: accessToken || undefined,
      expiresInSeconds: asNumber(rec.expires_in_seconds, 900),
    };
  }

  async refreshToken(): Promise<boolean> {
    const res = await this.fetchImpl(`${this.baseUrl}/api/v1/auth/token/refresh`, {
      method: 'POST',
      credentials: 'include',
      headers: {
        Accept: 'application/json',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({}),
    });
    const body = await this.safeParseJson(res);
    if (!res.ok) {
      const code = this.extractErrorCode(body, res.status);
      if (res.status === 401 && code === 'DEVICE_REVOKED') {
        this.handleDeviceRevoked();
        throw new WebApiError(401, 'DEVICE_REVOKED', this.extractErrorMessage(body, 'Device revoked'));
      }
      if (res.status === 401 && code === 'ACCOUNT_DELETED') {
        this.handleAccountDeleted();
        throw new WebApiError(401, 'ACCOUNT_DELETED', this.extractErrorMessage(body, 'Account deleted'));
      }
      return false;
    }
    const rec = asRecord(body);
    const nextToken = asString(rec.access_token);
    if (nextToken) {
      this.inMemoryAccessToken = nextToken;
    }
    return true;
  }

  async logout(): Promise<void> {
    try {
      await this.authorizedJsonRequest('/api/v1/auth/logout', {
        method: 'POST',
        body: JSON.stringify({}),
      });
    } finally {
      this.clearMemorySession();
    }
  }

  async pullChanges(cursor = 0, limit = 200): Promise<WebSyncPullResponse> {
    const safeCursor = Math.max(0, Math.trunc(cursor));
    const safeLimit = Math.min(500, Math.max(1, Math.trunc(limit)));
    const data = await this.authorizedJsonRequest(
      `/api/v1/sync/pull?cursor=${safeCursor}&limit=${safeLimit}`,
      { method: 'GET' },
    );
    const rec = asRecord(data);
    const rawChanges = Array.isArray(rec.changes) ? rec.changes : [];
    const changes: WebSyncChangeItem[] = rawChanges.map((item) => {
      const row = asRecord(item);
      return {
        revision: asNumber(row.revision, 0),
        change_id: asString(row.change_id),
        entity_type: asString(row.entity_type),
        entity_id: asString(row.entity_id),
        operation: row.operation === 'delete' ? 'delete' : 'upsert',
        payload: asRecord(row.payload ?? row.payload_json),
        server_received_at: asString(row.server_received_at) || undefined,
      };
    });
    return {
      changes,
      next_cursor: asNumber(rec.next_cursor, safeCursor),
      has_more: asBoolean(rec.has_more, false),
    };
  }

  async initSnapshot(): Promise<WebSnapshotInitResponse> {
    const data = await this.authorizedJsonRequest('/api/v1/sync/snapshot/init', {
      method: 'POST',
      body: JSON.stringify({}),
    });
    const rec = asRecord(data);
    return {
      snapshot_revision: asNumber(rec.snapshot_revision, 0),
      expires_at: asString(rec.expires_at) || undefined,
    };
  }

  async getSnapshotPage(
    snapshotRevision: number,
    afterId: string | null = null,
    limit = 200,
  ): Promise<WebSnapshotPageResponse> {
    const params = new URLSearchParams();
    params.set('snapshot_revision', String(Math.max(0, Math.trunc(snapshotRevision))));
    params.set('limit', String(Math.min(500, Math.max(1, Math.trunc(limit)))));
    if (afterId) {
      params.set('after_id', afterId);
    }
    const data = await this.authorizedJsonRequest(
      `/api/v1/sync/snapshot/page?${params.toString()}`,
      { method: 'GET' },
    );
    const rec = asRecord(data);
    const rawItems = Array.isArray(rec.items) ? rec.items : [];
    const items: WebSnapshotPageItem[] = rawItems.map((entry) => {
      const row = asRecord(entry);
      return {
        id: asString(row.id ?? row.entity_id),
        entity_type: asString(row.entity_type),
        entity_id: asString(row.entity_id ?? row.id),
        payload: asRecord(row.payload ?? row.payload_json),
        revision: row.revision !== undefined ? asNumber(row.revision, 0) : undefined,
      };
    });
    const nextAfterId =
      typeof rec.next_after_id === 'string' && rec.next_after_id.trim()
        ? rec.next_after_id.trim()
        : null;
    return {
      snapshot_revision: asNumber(rec.snapshot_revision, snapshotRevision),
      items,
      next_after_id: nextAfterId,
      has_more: asBoolean(rec.has_more, false),
    };
  }

  async getPreferences(): Promise<WebAccountPreferences> {
    const data = await this.authorizedJsonRequest('/api/v1/account/preferences', {
      method: 'GET',
    });
    return this.parsePreferences(data);
  }

  async updatePreferences(
    patch: Partial<WebAccountPreferences>,
  ): Promise<WebAccountPreferences> {
    const data = await this.authorizedJsonRequest('/api/v1/account/preferences', {
      method: 'PATCH',
      body: JSON.stringify(patch),
    });
    return this.parsePreferences(data);
  }

  async listDevices(): Promise<WebDeviceRecord[]> {
    const data = await this.authorizedJsonRequest('/api/v1/account/devices', {
      method: 'GET',
    });
    const rec = asRecord(data);
    const rawDevices = Array.isArray(rec.devices)
      ? rec.devices
      : Array.isArray(data)
        ? data
        : [];
    return rawDevices.map((entry) => {
      const row = asRecord(entry);
      return {
        device_id: asString(row.device_id ?? row.id),
        device_name: asString(row.device_name, 'Device'),
        platform: asString(row.platform, 'web'),
        device_class: asString(row.device_class, 'web'),
        app_version: asString(row.app_version) || undefined,
        last_sync_at: typeof row.last_sync_at === 'string' ? row.last_sync_at : null,
        revoked_at: typeof row.revoked_at === 'string' ? row.revoked_at : null,
        is_current: asBoolean(row.is_current, false),
      };
    });
  }

  async revokeDevice(deviceId: string): Promise<void> {
    await this.authorizedJsonRequest(
      `/api/v1/account/devices/${encodeURIComponent(deviceId)}/revoke`,
      {
        method: 'POST',
        body: JSON.stringify({}),
      },
    );
  }

  async createAccountExport(): Promise<WebAccountExportRecord> {
    const data = await this.authorizedJsonRequest('/api/v1/account/export', {
      method: 'POST',
      body: JSON.stringify({}),
    });
    return this.parseExportRecord(data);
  }

  async getAccountExport(exportId: string): Promise<WebAccountExportRecord> {
    const data = await this.authorizedJsonRequest(
      `/api/v1/account/export/${encodeURIComponent(exportId)}`,
      { method: 'GET' },
    );
    return this.parseExportRecord(data);
  }

  async downloadAccountExport(downloadUrl: string, hasRetried = false): Promise<{ blob: Blob; filename: string }> {
    const targetUrl = downloadUrl.startsWith('/') ? `${this.baseUrl}${downloadUrl}` : downloadUrl;
    const res = await this.fetchImpl(targetUrl, {
      method: 'GET',
      credentials: 'include',
      headers: this.buildHeaders(false),
    });
    if (res.ok) {
      const blob = await res.blob();
      const cd = res.headers?.get('content-disposition') ?? '';
      const match = /filename="?([^";]+)"?/i.exec(cd);
      return {
        blob,
        filename: match?.[1] || 'maktaba-export.json',
      };
    }
    const body = await this.safeParseJson(res);
    const code = this.extractErrorCode(body, res.status);
    const message = this.extractErrorMessage(body, `Download failed with HTTP ${res.status}`);
    if (res.status === 401 && code === 'TOKEN_EXPIRED' && !hasRetried) {
      const refreshed = await this.refreshToken();
      if (refreshed) {
        return this.downloadAccountExport(downloadUrl, true);
      }
    }
    throw new WebApiError(res.status, code, message);
  }

  async deleteAccount(): Promise<void> {
    await this.authorizedJsonRequest('/api/v1/account', {
      method: 'DELETE',
    });
    this.clearMemorySession();
  }

  private parseExportRecord(data: unknown): WebAccountExportRecord {
    const rec = asRecord(data);
    const rawUrl =
      typeof rec.download_url === 'string' && rec.download_url.trim()
        ? rec.download_url.trim()
        : null;
    const downloadUrl =
      rawUrl && rawUrl.startsWith('/') ? `${this.baseUrl}${rawUrl}` : rawUrl;
    return {
      export_id: asString(rec.export_id),
      status: parseExportStatus(rec.status),
      download_url: downloadUrl,
      expires_at:
        typeof rec.expires_at === 'string' && rec.expires_at.trim()
          ? rec.expires_at.trim()
          : null,
    };
  }

  private parsePreferences(data: unknown): WebAccountPreferences {
    const rec = asRecord(data);
    const fmt = rec.preferred_restore_format;
    const preferredFormat: 'unicode' | 'pdf' | 'both' =
      fmt === 'pdf' || fmt === 'both' ? fmt : 'unicode';
    return {
      sync_annotations_enabled: asBoolean(rec.sync_annotations_enabled, true),
      sync_history_enabled: asBoolean(rec.sync_history_enabled, true),
      remember_downloads_enabled: asBoolean(rec.remember_downloads_enabled, true),
      wifi_only_default: asBoolean(rec.wifi_only_default, true),
      auto_download_enabled: asBoolean(rec.auto_download_enabled, false),
      preferred_restore_format: preferredFormat,
    };
  }

  private buildHeaders(hasBody: boolean): Record<string, string> {
    const headers: Record<string, string> = {
      Accept: 'application/json',
    };
    if (hasBody) {
      headers['Content-Type'] = 'application/json';
    }
    if (this.inMemoryAccessToken) {
      headers.Authorization = `Bearer ${this.inMemoryAccessToken}`;
    }
    return headers;
  }

  private async rawJsonRequest(path: string, init: RequestInit): Promise<unknown> {
    const hasBody = init.body !== undefined;
    const res = await this.fetchImpl(`${this.baseUrl}${path}`, {
      ...init,
      credentials: 'include',
      headers: {
        ...this.buildHeaders(hasBody),
        ...(init.headers as Record<string, string> | undefined),
      },
    });
    const body = await this.safeParseJson(res);
    if (!res.ok) {
      const code = this.extractErrorCode(body, res.status);
      const message = this.extractErrorMessage(body, `Request failed with HTTP ${res.status}`);
      throw new WebApiError(res.status, code, message);
    }
    return body;
  }

  private async authorizedJsonRequest(
    path: string,
    init: RequestInit,
    hasRetried = false,
  ): Promise<unknown> {
    const hasBody = init.body !== undefined;
    const res = await this.fetchImpl(`${this.baseUrl}${path}`, {
      ...init,
      credentials: 'include',
      headers: {
        ...this.buildHeaders(hasBody),
        ...(init.headers as Record<string, string> | undefined),
      },
    });
    const body = await this.safeParseJson(res);
    if (res.ok) {
      return body;
    }

    const code = this.extractErrorCode(body, res.status);
    const message = this.extractErrorMessage(body, `Request failed with HTTP ${res.status}`);

    if (res.status === 401 && code === 'DEVICE_REVOKED') {
      this.handleDeviceRevoked();
      throw new WebApiError(401, 'DEVICE_REVOKED', message);
    }

    if (res.status === 401 && code === 'ACCOUNT_DELETED') {
      this.handleAccountDeleted();
      throw new WebApiError(401, 'ACCOUNT_DELETED', message);
    }

    if (res.status === 401 && code === 'TOKEN_EXPIRED' && !hasRetried) {
      const refreshed = await this.refreshToken();
      if (refreshed) {
        return this.authorizedJsonRequest(path, init, true);
      }
    }

    throw new WebApiError(res.status, code, message);
  }

  private handleDeviceRevoked(): void {
    this.clearMemorySession();
    this.onDeviceRevoked?.();
  }

  private handleAccountDeleted(): void {
    this.clearMemorySession();
    this.onAccountDeleted?.();
  }

  private async safeParseJson(res: Response): Promise<unknown> {
    const text = await res.text();
    if (!text.trim()) {
      return {};
    }
    try {
      return JSON.parse(text) as unknown;
    } catch {
      return { message: text };
    }
  }

  private extractErrorCode(body: unknown, status: number): string {
    const rec = asRecord(body);
    const errObj = asRecord(rec.error);
    const rawCode = asString(rec.code ?? errObj.code);
    if (rawCode) return rawCode;
    if (status === 410) return 'RESYNC_REQUIRED';
    if (status === 401) return 'UNAUTHORIZED';
    return `HTTP_${status}`;
  }

  private extractErrorMessage(body: unknown, fallback: string): string {
    const rec = asRecord(body);
    const errObj = asRecord(rec.error);
    const msg = asString(rec.message ?? errObj.message);
    return msg || fallback;
  }
}
