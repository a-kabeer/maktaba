import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:maktabatul_kabeer/core/identity/db_identity.dart';

class BookmarkRow {
  const BookmarkRow({
    required this.id,
    required this.bookId,
    required this.volume,
    required this.page,
    this.label,
    this.editionId = 'ed-1',
    this.passageId,
    this.pdfPageNo,
    this.ownerUserId,
    this.revision = 0,
    this.deletedAt,
    this.syncState = 'local_only',
  });

  final String id;
  final String bookId;
  final int volume;
  final int page;
  final String? label;
  final String editionId;
  final String? passageId;
  final int? pdfPageNo;
  final String? ownerUserId;
  final int revision;
  final String? deletedAt;
  final String syncState;
}

class NoteRow {
  const NoteRow({
    required this.id,
    required this.bookId,
    required this.editionId,
    required this.bodyMarkdown,
    required this.updatedAt,
    this.ownerUserId,
    this.passageId,
    this.pdfPageNo,
    this.conflictOfId,
    this.revision = 0,
    this.deletedAt,
    this.syncState = 'local_only',
  });

  final String id;
  final String? ownerUserId;
  final String bookId;
  final String editionId;
  final String? passageId;
  final int? pdfPageNo;
  final String bodyMarkdown;
  final String? conflictOfId;
  final int revision;
  final String updatedAt;
  final String? deletedAt;
  final String syncState;
}

class HighlightRow {
  const HighlightRow({
    required this.id,
    required this.bookId,
    required this.editionId,
    required this.anchorType,
    required this.color,
    required this.updatedAt,
    this.ownerUserId,
    this.passageId,
    this.charStart,
    this.charEnd,
    this.pdfPageNo,
    this.pdfRectsNormJson,
    this.revision = 0,
    this.deletedAt,
    this.syncState = 'local_only',
  });

  final String id;
  final String? ownerUserId;
  final String bookId;
  final String editionId;
  final String anchorType;
  final String? passageId;
  final int? charStart;
  final int? charEnd;
  final int? pdfPageNo;
  final String? pdfRectsNormJson;
  final String color;
  final int revision;
  final String updatedAt;
  final String? deletedAt;
  final String syncState;
}

class ReadingProgressRow {
  const ReadingProgressRow({
    required this.bookId,
    required this.editionId,
    required this.activeMode,
    required this.scrollRatio,
    required this.deviceId,
    required this.updatedAt,
    this.ownerUserId,
    this.passageId,
    this.pdfPageNo,
    this.revision = 0,
    this.deletedAt,
    this.syncState = 'local_only',
  });

  final String bookId;
  final String editionId;
  final String? ownerUserId;
  final String? passageId;
  final int? pdfPageNo;
  final String activeMode;
  final double scrollRatio;
  final String deviceId;
  final int revision;
  final String updatedAt;
  final String? deletedAt;
  final String syncState;
}

class ReadingSessionRow {
  const ReadingSessionRow({
    required this.id,
    required this.name,
    required this.tabsJson,
    required this.activeTabIndex,
    required this.isAutosave,
    required this.updatedAt,
    this.ownerUserId,
    this.revision = 0,
    this.deletedAt,
    this.syncState = 'local_only',
  });

  final String id;
  final String? ownerUserId;
  final String name;
  final String tabsJson;
  final int activeTabIndex;
  final bool isAutosave;
  final int revision;
  final String updatedAt;
  final String? deletedAt;
  final String syncState;
}

class LocalCatalogRow {
  const LocalCatalogRow({
    required this.bookId,
    required this.title,
    required this.author,
    required this.language,
    this.pdfPath,
  });

  final String bookId;
  final String title;
  final String author;
  final String language;
  final String? pdfPath;
}

/// Fast local SQLite persistence (`sqlite3`, zero FTS5) for bookmarks,
/// search history, settings, and local catalog indexing.
class LocalUserDatabase {
  LocalUserDatabase._(this._db, this._sessionContext) {
    try {
      _initSchema();
    } on Object {
      _db.dispose();
      rethrow;
    }
  }

  factory LocalUserDatabase.open(
    String path, {
    SessionContext context = const GuestSessionContext(),
  }) => LocalUserDatabase._(sqlite3.open(path), context);

  factory LocalUserDatabase.inMemory() =>
      LocalUserDatabase._(sqlite3.openInMemory(), const GuestSessionContext());

  final Database _db;
  final SessionContext _sessionContext;

  DbIdentity get identity {
    final row = _db
        .select(
          'SELECT db_kind, owner_user_id, schema_version FROM db_identity WHERE singleton_id = 1',
        )
        .single;
    return DbIdentity(
      dbKind: row['db_kind'] as String,
      ownerUserId: row['owner_user_id'] as String?,
      schemaVersion: row['schema_version'] as int,
    );
  }

  void _initSchema() {
    _db.execute('PRAGMA journal_mode = WAL;');
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS db_identity (
        singleton_id INTEGER PRIMARY KEY CHECK (singleton_id = 1),
        db_kind TEXT NOT NULL CHECK (db_kind IN ('guest','user')),
        owner_user_id TEXT NULL,
        schema_version INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        CHECK ((db_kind = 'guest' AND owner_user_id IS NULL) OR (db_kind = 'user' AND owner_user_id IS NOT NULL))
      );

      CREATE TABLE IF NOT EXISTS bookmarks (
        id         TEXT PRIMARY KEY,
        owner_user_id TEXT NULL,
        book_id    TEXT NOT NULL,
        edition_id TEXT NOT NULL DEFAULT 'ed-1',
        passage_id TEXT NULL,
        pdf_page_no INTEGER NULL,
        volume     INTEGER NOT NULL,
        page       INTEGER NOT NULL,
        label      TEXT NULL,
        revision   INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT '',
        deleted_at TEXT NULL,
        sync_state TEXT NOT NULL DEFAULT 'local_only' CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
        created_at INTEGER NOT NULL,
        CHECK (passage_id IS NOT NULL OR pdf_page_no IS NOT NULL OR page >= 1)
      );
      CREATE INDEX IF NOT EXISTS idx_bm_book_page ON bookmarks(book_id, volume, page);

      CREATE TABLE IF NOT EXISTS notes (
        id             TEXT PRIMARY KEY,
        owner_user_id  TEXT NULL,
        book_id        TEXT NOT NULL,
        edition_id     TEXT NOT NULL,
        passage_id     TEXT NULL,
        pdf_page_no    INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
        body_markdown  TEXT NOT NULL,
        conflict_of_id TEXT NULL,
        revision       INTEGER NOT NULL DEFAULT 0,
        updated_at     TEXT NOT NULL,
        deleted_at     TEXT NULL,
        sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
      );
      CREATE INDEX IF NOT EXISTS idx_notes_book ON notes(book_id, edition_id, deleted_at);
      CREATE INDEX IF NOT EXISTS idx_notes_conflict ON notes(conflict_of_id);

      CREATE TABLE IF NOT EXISTS highlights (
        id                  TEXT PRIMARY KEY,
        owner_user_id       TEXT NULL,
        book_id             TEXT NOT NULL,
        edition_id          TEXT NOT NULL,
        anchor_type         TEXT NOT NULL CHECK (anchor_type IN ('unicode','pdf')),
        passage_id          TEXT NULL,
        char_start          INTEGER NULL,
        char_end            INTEGER NULL,
        pdf_page_no         INTEGER NULL,
        pdf_rects_norm_json TEXT NULL,
        color               TEXT NOT NULL,
        revision            INTEGER NOT NULL DEFAULT 0,
        updated_at          TEXT NOT NULL,
        deleted_at          TEXT NULL,
        sync_state          TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
        CHECK (
          (anchor_type = 'unicode' AND passage_id IS NOT NULL AND char_start >= 0 AND char_end > char_start)
          OR (anchor_type = 'pdf' AND pdf_page_no >= 1 AND pdf_rects_norm_json IS NOT NULL)
        )
      );
      CREATE INDEX IF NOT EXISTS idx_hl_book ON highlights(book_id, edition_id, deleted_at);

      CREATE TABLE IF NOT EXISTS search_history (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        query      TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS app_settings (
        key   TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS local_catalog (
        book_id  TEXT PRIMARY KEY,
        title    TEXT NOT NULL,
        author   TEXT NOT NULL,
        language TEXT NOT NULL,
        pdf_path TEXT NULL
      );

      CREATE TABLE IF NOT EXISTS reading_progress (
        book_id       TEXT NOT NULL,
        edition_id    TEXT NOT NULL,
        owner_user_id TEXT NULL,
        passage_id    TEXT NULL,
        pdf_page_no   INTEGER NULL,
        active_mode   TEXT NOT NULL CHECK (active_mode IN ('unicode','pdf')),
        scroll_ratio  REAL NOT NULL CHECK (scroll_ratio >= 0.0 AND scroll_ratio <= 1.0),
        device_id     TEXT NOT NULL,
        revision      INTEGER NOT NULL DEFAULT 0,
        updated_at    TEXT NOT NULL,
        deleted_at    TEXT NULL,
        sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
        PRIMARY KEY (book_id, edition_id)
      );
      CREATE INDEX IF NOT EXISTS idx_rp_recent ON reading_progress(updated_at DESC);

      CREATE TABLE IF NOT EXISTS reading_sessions (
        id             TEXT PRIMARY KEY,
        owner_user_id  TEXT NULL,
        name           TEXT NOT NULL,
        tabs_json      TEXT NOT NULL,
        active_tab_idx INTEGER NOT NULL DEFAULT 0 CHECK (active_tab_idx >= 0),
        is_autosave    INTEGER NOT NULL DEFAULT 0 CHECK (is_autosave IN (0, 1)),
        revision       INTEGER NOT NULL DEFAULT 0,
        updated_at     TEXT NOT NULL,
        deleted_at     TEXT NULL,
        sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
      );
      CREATE INDEX IF NOT EXISTS idx_rs_active ON reading_sessions(deleted_at, updated_at DESC);

      CREATE TABLE IF NOT EXISTS ignored_books (
        book_id       TEXT NOT NULL,
        edition_id    TEXT NOT NULL,
        owner_user_id TEXT NULL,
        revision      INTEGER NOT NULL DEFAULT 0,
        updated_at    TEXT NOT NULL,
        deleted_at    TEXT NULL,
        sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
        PRIMARY KEY (book_id, edition_id)
      );
      CREATE INDEX IF NOT EXISTS idx_ib_active ON ignored_books(deleted_at);
    ''');

    _ensureColumn('bookmarks', 'owner_user_id', 'TEXT NULL');
    _ensureColumn('bookmarks', 'edition_id', "TEXT NOT NULL DEFAULT 'ed-1'");
    _ensureColumn('bookmarks', 'passage_id', 'TEXT NULL');
    _ensureColumn('bookmarks', 'pdf_page_no', 'INTEGER NULL');
    _ensureColumn('bookmarks', 'revision', 'INTEGER NOT NULL DEFAULT 0');
    _ensureColumn('bookmarks', 'updated_at', "TEXT NOT NULL DEFAULT ''");
    _ensureColumn('bookmarks', 'deleted_at', 'TEXT NULL');
    _ensureColumn(
      'bookmarks',
      'sync_state',
      "TEXT NOT NULL DEFAULT 'local_only'",
    );
    _db.execute('''
      UPDATE bookmarks
      SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', created_at / 1000.0, 'unixepoch')
      WHERE updated_at = '';
      UPDATE bookmarks SET pdf_page_no = page
      WHERE passage_id IS NULL AND pdf_page_no IS NULL AND page >= 1;
    ''');

    final identityRows = _db.select(
      'SELECT db_kind, owner_user_id, schema_version FROM db_identity WHERE singleton_id = 1',
    );
    if (identityRows.isEmpty) {
      final (dbKind, ownerUserId) = switch (_sessionContext) {
        GuestSessionContext() => ('guest', null),
        AuthenticatedSessionContext(:final userId) => ('user', userId),
      };
      _db.execute(
        '''
        INSERT INTO db_identity (singleton_id, db_kind, owner_user_id, schema_version, created_at)
        VALUES (1, ?, ?, 1, ?)
        ''',
        [dbKind, ownerUserId, DateTime.now().toUtc().toIso8601String()],
      );
    }
    identity.assertMatches(_sessionContext);
  }

  void _ensureColumn(String table, String column, String declaration) {
    final columns = _db
        .select('PRAGMA table_info($table)')
        .map((row) => row['name'] as String)
        .toSet();
    if (!columns.contains(column)) {
      _db.execute('ALTER TABLE $table ADD COLUMN $column $declaration');
    }
  }

  void addBookmark(BookmarkRow bm) {
    _db.execute(
      '''
      INSERT INTO bookmarks (
        id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no,
        volume, page, label, revision, updated_at, deleted_at, sync_state, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        owner_user_id = excluded.owner_user_id,
        book_id = excluded.book_id,
        edition_id = excluded.edition_id,
        passage_id = excluded.passage_id,
        pdf_page_no = excluded.pdf_page_no,
        volume = excluded.volume,
        page = excluded.page,
        label = excluded.label,
        revision = excluded.revision,
        updated_at = excluded.updated_at,
        deleted_at = NULL,
        sync_state = excluded.sync_state
      ''',
      [
        bm.id,
        bm.ownerUserId,
        bm.bookId,
        bm.editionId,
        bm.passageId,
        bm.pdfPageNo ?? (bm.passageId == null ? bm.page : null),
        bm.volume,
        bm.page,
        bm.label,
        bm.revision,
        DateTime.now().toUtc().toIso8601String(),
        bm.syncState,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  List<BookmarkRow> listBookmarks({
    String? bookId,
    bool includeDeleted = false,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (bookId != null) {
      where.add('book_id = ?');
      args.add(bookId);
    }
    if (!includeDeleted) where.add('deleted_at IS NULL');
    final rows = _db.select('''
      SELECT id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no,
             volume, page, label, revision, deleted_at, sync_state
      FROM bookmarks ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY created_at DESC
      ''', args);
    return rows
        .map(
          (r) => BookmarkRow(
            id: r['id'] as String,
            ownerUserId: r['owner_user_id'] as String?,
            bookId: r['book_id'] as String,
            editionId: r['edition_id'] as String,
            passageId: r['passage_id'] as String?,
            pdfPageNo: r['pdf_page_no'] as int?,
            volume: r['volume'] as int,
            page: r['page'] as int,
            label: r['label'] as String?,
            revision: r['revision'] as int,
            deletedAt: r['deleted_at'] as String?,
            syncState: r['sync_state'] as String,
          ),
        )
        .toList();
  }

  void removeBookmark(String id) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      "UPDATE bookmarks SET deleted_at = ?, updated_at = ?, sync_state = 'local_only' WHERE id = ?",
      [now, now, id],
    );
  }

  void upsertNote(NoteRow note) {
    _db.execute(
      '''
      INSERT INTO notes (
        id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no,
        body_markdown, conflict_of_id, revision, updated_at, deleted_at, sync_state
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        owner_user_id = excluded.owner_user_id,
        book_id = excluded.book_id,
        edition_id = excluded.edition_id,
        passage_id = excluded.passage_id,
        pdf_page_no = excluded.pdf_page_no,
        body_markdown = excluded.body_markdown,
        conflict_of_id = excluded.conflict_of_id,
        revision = excluded.revision,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        sync_state = excluded.sync_state
      ''',
      [
        note.id,
        note.ownerUserId,
        note.bookId,
        note.editionId,
        note.passageId,
        note.pdfPageNo,
        note.bodyMarkdown,
        note.conflictOfId,
        note.revision,
        note.updatedAt,
        note.deletedAt,
        note.syncState,
      ],
    );
  }

  List<NoteRow> listNotes({String? bookId, bool includeDeleted = false}) {
    final where = <String>[];
    final args = <Object?>[];
    if (bookId != null) {
      where.add('book_id = ?');
      args.add(bookId);
    }
    if (!includeDeleted) where.add('deleted_at IS NULL');
    final sql =
        '''
      SELECT id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no,
             body_markdown, conflict_of_id, revision, updated_at, deleted_at, sync_state
      FROM notes
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY updated_at DESC
    ''';
    return _db
        .select(sql, args)
        .map(
          (r) => NoteRow(
            id: r['id'] as String,
            ownerUserId: r['owner_user_id'] as String?,
            bookId: r['book_id'] as String,
            editionId: r['edition_id'] as String,
            passageId: r['passage_id'] as String?,
            pdfPageNo: r['pdf_page_no'] as int?,
            bodyMarkdown: r['body_markdown'] as String,
            conflictOfId: r['conflict_of_id'] as String?,
            revision: r['revision'] as int,
            updatedAt: r['updated_at'] as String,
            deletedAt: r['deleted_at'] as String?,
            syncState: r['sync_state'] as String,
          ),
        )
        .toList();
  }

  void removeNote(String id) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      "UPDATE notes SET deleted_at = ?, updated_at = ?, sync_state = 'local_only' WHERE id = ?",
      [now, now, id],
    );
  }

  void upsertHighlight(HighlightRow highlight) {
    if (highlight.anchorType == 'unicode') {
      if (highlight.passageId == null ||
          highlight.charStart == null ||
          highlight.charEnd == null ||
          highlight.charStart! < 0 ||
          highlight.charEnd! <= highlight.charStart!) {
        throw ArgumentError(
          'Unicode highlights require a valid passage range.',
        );
      }
    } else if (highlight.anchorType == 'pdf') {
      if (highlight.pdfPageNo == null || highlight.pdfPageNo! < 1) {
        throw ArgumentError(
          'PDF highlights require a page and normalized rectangles.',
        );
      }
      final decodedRects = highlight.pdfRectsNormJson == null
          ? null
          : jsonDecode(highlight.pdfRectsNormJson!);
      if (decodedRects is! List || decodedRects.isEmpty) {
        throw ArgumentError(
          'PDF highlights require a page and normalized rectangles.',
        );
      }
      for (final rect in decodedRects) {
        final values = <num>[];
        if (rect is Map) {
          for (final value in rect.values) {
            if (value is! num) {
              throw ArgumentError('PDF rectangle coordinates must be numeric.');
            }
            values.add(value);
          }
        } else if (rect is List) {
          for (final value in rect) {
            if (value is! num) {
              throw ArgumentError('PDF rectangle coordinates must be numeric.');
            }
            values.add(value);
          }
        } else {
          throw ArgumentError(
            'PDF rectangles must be coordinate objects or arrays.',
          );
        }
        if (values.length < 4 ||
            values.any((value) => !value.isFinite || value < 0 || value > 1)) {
          throw ArgumentError(
            'PDF rectangle coordinates must be normalized to [0, 1].',
          );
        }
      }
    } else {
      throw ArgumentError.value(highlight.anchorType, 'anchorType');
    }

    _db.execute(
      '''
      INSERT INTO highlights (
        id, owner_user_id, book_id, edition_id, anchor_type, passage_id,
        char_start, char_end, pdf_page_no, pdf_rects_norm_json, color,
        revision, updated_at, deleted_at, sync_state
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        owner_user_id = excluded.owner_user_id,
        book_id = excluded.book_id,
        edition_id = excluded.edition_id,
        anchor_type = excluded.anchor_type,
        passage_id = excluded.passage_id,
        char_start = excluded.char_start,
        char_end = excluded.char_end,
        pdf_page_no = excluded.pdf_page_no,
        pdf_rects_norm_json = excluded.pdf_rects_norm_json,
        color = excluded.color,
        revision = excluded.revision,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        sync_state = excluded.sync_state
      ''',
      [
        highlight.id,
        highlight.ownerUserId,
        highlight.bookId,
        highlight.editionId,
        highlight.anchorType,
        highlight.passageId,
        highlight.charStart,
        highlight.charEnd,
        highlight.pdfPageNo,
        highlight.pdfRectsNormJson,
        highlight.color,
        highlight.revision,
        highlight.updatedAt,
        highlight.deletedAt,
        highlight.syncState,
      ],
    );
  }

  List<HighlightRow> listHighlights({
    String? bookId,
    bool includeDeleted = false,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (bookId != null) {
      where.add('book_id = ?');
      args.add(bookId);
    }
    if (!includeDeleted) where.add('deleted_at IS NULL');
    final sql =
        '''
      SELECT id, owner_user_id, book_id, edition_id, anchor_type, passage_id,
             char_start, char_end, pdf_page_no, pdf_rects_norm_json, color,
             revision, updated_at, deleted_at, sync_state
      FROM highlights
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY updated_at DESC
    ''';
    return _db
        .select(sql, args)
        .map(
          (r) => HighlightRow(
            id: r['id'] as String,
            ownerUserId: r['owner_user_id'] as String?,
            bookId: r['book_id'] as String,
            editionId: r['edition_id'] as String,
            anchorType: r['anchor_type'] as String,
            passageId: r['passage_id'] as String?,
            charStart: r['char_start'] as int?,
            charEnd: r['char_end'] as int?,
            pdfPageNo: r['pdf_page_no'] as int?,
            pdfRectsNormJson: r['pdf_rects_norm_json'] as String?,
            color: r['color'] as String,
            revision: r['revision'] as int,
            updatedAt: r['updated_at'] as String,
            deletedAt: r['deleted_at'] as String?,
            syncState: r['sync_state'] as String,
          ),
        )
        .toList();
  }

  void removeHighlight(String id) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      "UPDATE highlights SET deleted_at = ?, updated_at = ?, sync_state = 'local_only' WHERE id = ?",
      [now, now, id],
    );
  }

  void upsertReadingProgress(ReadingProgressRow progress) {
    _db.execute(
      '''
      INSERT INTO reading_progress (
        book_id, edition_id, owner_user_id, passage_id, pdf_page_no,
        active_mode, scroll_ratio, device_id, revision, updated_at, deleted_at, sync_state
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(book_id, edition_id) DO UPDATE SET
        owner_user_id = excluded.owner_user_id,
        passage_id = excluded.passage_id,
        pdf_page_no = excluded.pdf_page_no,
        active_mode = excluded.active_mode,
        scroll_ratio = excluded.scroll_ratio,
        device_id = excluded.device_id,
        revision = excluded.revision,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        sync_state = excluded.sync_state
      ''',
      [
        progress.bookId,
        progress.editionId,
        progress.ownerUserId,
        progress.passageId,
        progress.pdfPageNo,
        progress.activeMode,
        progress.scrollRatio,
        progress.deviceId,
        progress.revision,
        progress.updatedAt,
        progress.deletedAt,
        progress.syncState,
      ],
    );
  }

  ReadingProgressRow? getReadingProgress(
    String bookId, {
    required String editionId,
  }) {
    final rows = _db.select(
      '''
      SELECT book_id, edition_id, owner_user_id, passage_id, pdf_page_no,
             active_mode, scroll_ratio, device_id, revision, updated_at, deleted_at, sync_state
      FROM reading_progress WHERE book_id = ? AND edition_id = ? AND deleted_at IS NULL
      ''',
      [bookId, editionId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return ReadingProgressRow(
      bookId: r['book_id'] as String,
      editionId: r['edition_id'] as String,
      ownerUserId: r['owner_user_id'] as String?,
      passageId: r['passage_id'] as String?,
      pdfPageNo: r['pdf_page_no'] as int?,
      activeMode: r['active_mode'] as String,
      scrollRatio: (r['scroll_ratio'] as num).toDouble(),
      deviceId: r['device_id'] as String,
      revision: r['revision'] as int,
      updatedAt: r['updated_at'] as String,
      deletedAt: r['deleted_at'] as String?,
      syncState: r['sync_state'] as String,
    );
  }

  void upsertReadingSession(ReadingSessionRow session) {
    if (session.activeTabIndex < 0) {
      throw ArgumentError.value(session.activeTabIndex, 'activeTabIndex');
    }
    final tabs = jsonDecode(session.tabsJson);
    if (tabs is! List ||
        (tabs.isNotEmpty && session.activeTabIndex >= tabs.length)) {
      throw ArgumentError(
        'Reading session tabs or active tab index are invalid.',
      );
    }
    for (final tab in tabs) {
      if (tab is! Map ||
          tab['book_id'] is! String ||
          (tab['book_id'] as String).trim().isEmpty ||
          tab['edition_id'] is! String ||
          (tab['edition_id'] as String).trim().isEmpty) {
        throw ArgumentError(
          'Each reading session tab requires book_id and edition_id.',
        );
      }
      if (tab.containsKey('passage_id') && tab['passage_id'] is! String) {
        throw ArgumentError('passage_id must be a string.');
      }
      if (tab.containsKey('pdf_page_no') &&
          (tab['pdf_page_no'] is! int || (tab['pdf_page_no'] as int) < 1)) {
        throw ArgumentError('pdf_page_no must be a positive integer.');
      }
      if (tab.containsKey('active_mode') &&
          !const ['unicode', 'pdf'].contains(tab['active_mode'])) {
        throw ArgumentError('active_mode must be unicode or pdf.');
      }
      if (tab.containsKey('scroll_ratio')) {
        final ratio = tab['scroll_ratio'];
        if (ratio is! num || !ratio.isFinite || ratio < 0 || ratio > 1) {
          throw ArgumentError('scroll_ratio must be between 0 and 1.');
        }
      }
    }
    _db.execute(
      '''
      INSERT INTO reading_sessions (
        id, owner_user_id, name, tabs_json, active_tab_idx, is_autosave,
        revision, updated_at, deleted_at, sync_state
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        owner_user_id = excluded.owner_user_id,
        name = excluded.name,
        tabs_json = excluded.tabs_json,
        active_tab_idx = excluded.active_tab_idx,
        is_autosave = excluded.is_autosave,
        revision = excluded.revision,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        sync_state = excluded.sync_state
      ''',
      [
        session.id,
        session.ownerUserId,
        session.name,
        session.tabsJson,
        session.activeTabIndex,
        session.isAutosave ? 1 : 0,
        session.revision,
        session.updatedAt,
        session.deletedAt,
        session.syncState,
      ],
    );
  }

  List<ReadingSessionRow> listReadingSessions({bool includeDeleted = false}) {
    final rows = _db.select('''
      SELECT id, owner_user_id, name, tabs_json, active_tab_idx, is_autosave,
             revision, updated_at, deleted_at, sync_state
      FROM reading_sessions
      ${includeDeleted ? '' : 'WHERE deleted_at IS NULL'}
      ORDER BY updated_at DESC
    ''');
    return rows
        .map(
          (r) => ReadingSessionRow(
            id: r['id'] as String,
            ownerUserId: r['owner_user_id'] as String?,
            name: r['name'] as String,
            tabsJson: r['tabs_json'] as String,
            activeTabIndex: r['active_tab_idx'] as int,
            isAutosave: (r['is_autosave'] as int) == 1,
            revision: r['revision'] as int,
            updatedAt: r['updated_at'] as String,
            deletedAt: r['deleted_at'] as String?,
            syncState: r['sync_state'] as String,
          ),
        )
        .toList();
  }

  ReadingSessionRow? getAutosaveReadingSession() {
    final rows = _db.select('''
      SELECT id, owner_user_id, name, tabs_json, active_tab_idx, is_autosave,
             revision, updated_at, deleted_at, sync_state
      FROM reading_sessions
      WHERE is_autosave = 1 AND deleted_at IS NULL
      ORDER BY updated_at DESC
      LIMIT 1
    ''');
    if (rows.isEmpty) return null;
    final r = rows.first;
    return ReadingSessionRow(
      id: r['id'] as String,
      ownerUserId: r['owner_user_id'] as String?,
      name: r['name'] as String,
      tabsJson: r['tabs_json'] as String,
      activeTabIndex: r['active_tab_idx'] as int,
      isAutosave: (r['is_autosave'] as int) == 1,
      revision: r['revision'] as int,
      updatedAt: r['updated_at'] as String,
      deletedAt: r['deleted_at'] as String?,
      syncState: r['sync_state'] as String,
    );
  }

  void removeReadingSession(String id) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      "UPDATE reading_sessions SET deleted_at = ?, updated_at = ?, sync_state = 'local_only' WHERE id = ?",
      [now, now, id],
    );
  }

  void addSearchQuery(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _db.execute(
      'INSERT INTO search_history (query, created_at) VALUES (?, ?)',
      [trimmed, DateTime.now().millisecondsSinceEpoch],
    );
  }

  List<String> recentSearches({int limit = 20}) {
    final rows = _db.select(
      'SELECT query FROM search_history ORDER BY created_at DESC LIMIT ?',
      [limit],
    );
    return rows.map((r) => r['query'] as String).toList();
  }

  void setSetting(String key, String value) {
    _db.execute(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)',
      [key, value],
    );
  }

  String? getSetting(String key) {
    final rows = _db.select('SELECT value FROM app_settings WHERE key = ?', [
      key,
    ]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  String getOrCreateDeviceId() {
    final existing = getSetting('device_id');
    if (existing != null && _uuidRegex.hasMatch(existing)) return existing;
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    // RFC 4122 UUIDv4 version (4) and variant (10xx).
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final deviceId =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
    setSetting('device_id', deviceId);
    return deviceId;
  }

  void upsertCatalogEntry(LocalCatalogRow entry) {
    _db.execute(
      '''
      INSERT OR REPLACE INTO local_catalog (book_id, title, author, language, pdf_path)
      VALUES (?, ?, ?, ?, ?)
      ''',
      [entry.bookId, entry.title, entry.author, entry.language, entry.pdfPath],
    );
  }

  List<LocalCatalogRow> listCatalog() {
    final rows = _db.select(
      'SELECT book_id, title, author, language, pdf_path FROM local_catalog ORDER BY title',
    );
    return rows
        .map(
          (r) => LocalCatalogRow(
            bookId: r['book_id'] as String,
            title: r['title'] as String,
            author: r['author'] as String,
            language: r['language'] as String,
            pdfPath: r['pdf_path'] as String?,
          ),
        )
        .toList();
  }

  /// Marks a `(book_id, edition_id)` as ignored locally in Guest Mode (`F-101`, `sync_state = 'local_only'`).
  void ignoreBook(
    String bookId, {
    String editionId = 'ed-1',
    String? ownerUserId,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      '''
      INSERT INTO ignored_books (book_id, edition_id, owner_user_id, revision, updated_at, deleted_at, sync_state)
      VALUES (?, ?, ?, 0, ?, NULL, 'local_only')
      ON CONFLICT(book_id, edition_id) DO UPDATE SET
        updated_at = excluded.updated_at,
        deleted_at = NULL,
        sync_state = 'local_only'
      ''',
      [bookId, editionId, ownerUserId, now],
    );
  }

  /// Soft-deletes an ignored book entry locally (`deleted_at` tombstone).
  void unignoreBook(String bookId, {String editionId = 'ed-1'}) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      '''
      UPDATE ignored_books
      SET deleted_at = ?, updated_at = ?, sync_state = 'local_only'
      WHERE book_id = ? AND edition_id = ?
      ''',
      [now, now, bookId, editionId],
    );
  }

  /// Returns active (non-deleted) ignored composite keys (`book_id::edition_id`).
  Set<String> listIgnoredBookKeys() {
    final rows = _db.select(
      'SELECT book_id, edition_id FROM ignored_books WHERE deleted_at IS NULL',
    );
    return rows
        .map((r) => '${r['book_id'] as String}::${r['edition_id'] as String}')
        .toSet();
  }

  /// Returns active (non-deleted) ignored book IDs.
  Set<String> listIgnoredBookIds() {
    final rows = _db.select(
      'SELECT book_id FROM ignored_books WHERE deleted_at IS NULL',
    );
    return rows.map((r) => r['book_id'] as String).toSet();
  }

  /// Idempotently marks unsynced annotation rows (`local_only` / `pending`) as
  /// `paused_by_privacy` without deleting any local data (`F-118`).
  int pauseAnnotationsForPrivacy() {
    var changed = 0;
    for (final table in const ['bookmarks', 'notes', 'highlights']) {
      _db.execute(
        "UPDATE $table SET sync_state = 'paused_by_privacy' "
        "WHERE sync_state IN ('local_only', 'pending') AND deleted_at IS NULL",
      );
      changed += _db.updatedRows;
    }
    return changed;
  }

  /// Idempotently transitions `paused_by_privacy` rows back to `pending` so
  /// they resume syncing on the next cycle without duplicating mutations (`F-118`).
  int resumePausedPrivacyRows() {
    var changed = 0;
    for (final table in const [
      'bookmarks',
      'notes',
      'highlights',
      'reading_sessions',
    ]) {
      _db.execute(
        "UPDATE $table SET sync_state = 'pending' "
        "WHERE sync_state = 'paused_by_privacy'",
      );
      changed += _db.updatedRows;
    }
    return changed;
  }

  /// Idempotently pauses reading session history rows for privacy without deleting them.
  int pauseHistoryForPrivacy() {
    _db.execute(
      "UPDATE reading_sessions SET sync_state = 'paused_by_privacy' "
      "WHERE sync_state IN ('local_only', 'pending') AND deleted_at IS NULL",
    );
    return _db.updatedRows;
  }

  void close() => _db.dispose();
}
