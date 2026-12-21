import 'package:sqlite3/sqlite3.dart';

/// Record in `device/local_downloads.db` (`003_local_downloads.sql`, zero FTS5).
class LocalDownloadRow {
  const LocalDownloadRow({
    required this.bookId,
    required this.editionId,
    required this.format,
    required this.bookVersion,
    required this.relativePath,
    required this.compressedSizeBytes,
    required this.installedSizeBytes,
    required this.sha256,
    required this.indexState,
    required this.status,
    required this.installedAt,
    required this.lastVerifiedAt,
    this.etag,
  });

  final String bookId;
  final String editionId;
  final String format; // 'unicode' | 'pdf'
  final int bookVersion;
  final String relativePath;
  final int compressedSizeBytes;
  final int installedSizeBytes;
  final String sha256;
  final String? etag;
  final String indexState; // 'pending' | 'indexed' | 'not_applicable'
  final String status; // 'staging' | 'verified' | 'installed' | 'corrupt' | 'pending_gc'
  final String installedAt;
  final String lastVerifiedAt;
}

/// Device-local download registry (`003_local_downloads.sql`).
///
/// Strictly device-wide (never synced, survives sign-out and account deletion).
class LocalDownloadsDatabase {
  LocalDownloadsDatabase._(this._db) {
    _initSchema();
  }

  factory LocalDownloadsDatabase.open(String path) =>
      LocalDownloadsDatabase._(sqlite3.open(path));

  factory LocalDownloadsDatabase.inMemory() =>
      LocalDownloadsDatabase._(sqlite3.openInMemory());

  final Database _db;

  void _initSchema() {
    _db.execute('PRAGMA journal_mode = WAL;');
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS local_downloads (
        book_id               TEXT NOT NULL,
        edition_id            TEXT NOT NULL,
        format                TEXT NOT NULL CHECK (format IN ('unicode','pdf')),
        book_version          INTEGER NOT NULL,
        relative_path         TEXT NOT NULL,
        compressed_size_bytes INTEGER NOT NULL,
        installed_size_bytes  INTEGER NOT NULL,
        sha256                TEXT NOT NULL,
        etag                  TEXT NULL,
        index_state           TEXT NOT NULL DEFAULT 'pending' CHECK (index_state IN ('pending','indexed','not_applicable')),
        status                TEXT NOT NULL CHECK (status IN ('staging','verified','installed','corrupt','pending_gc')),
        installed_at          TEXT NOT NULL,
        last_verified_at      TEXT NOT NULL,
        PRIMARY KEY (book_id, edition_id, format, book_version)
      );
      CREATE INDEX IF NOT EXISTS idx_local_dl_status ON local_downloads(status);
    ''');
  }

  void upsertDownload(LocalDownloadRow row) {
    _db.execute(
      '''
      INSERT INTO local_downloads (
        book_id, edition_id, format, book_version, relative_path,
        compressed_size_bytes, installed_size_bytes, sha256, etag,
        index_state, status, installed_at, last_verified_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(book_id, edition_id, format, book_version) DO UPDATE SET
        relative_path = excluded.relative_path,
        compressed_size_bytes = excluded.compressed_size_bytes,
        installed_size_bytes = excluded.installed_size_bytes,
        sha256 = excluded.sha256,
        etag = excluded.etag,
        index_state = excluded.index_state,
        status = excluded.status,
        installed_at = excluded.installed_at,
        last_verified_at = excluded.last_verified_at
      ''',
      [
        row.bookId,
        row.editionId,
        row.format,
        row.bookVersion,
        row.relativePath,
        row.compressedSizeBytes,
        row.installedSizeBytes,
        row.sha256,
        row.etag,
        row.indexState,
        row.status,
        row.installedAt,
        row.lastVerifiedAt,
      ],
    );
  }

  LocalDownloadRow? getDownload({
    required String bookId,
    required String editionId,
    required String format,
    required int bookVersion,
  }) {
    final rows = _db.select(
      '''
      SELECT * FROM local_downloads
      WHERE book_id = ? AND edition_id = ? AND format = ? AND book_version = ?
      LIMIT 1
      ''',
      [bookId, editionId, format, bookVersion],
    );
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  List<LocalDownloadRow> listForBook(String bookId, {String? editionId}) {
    final rows = editionId == null
        ? _db.select(
            'SELECT * FROM local_downloads WHERE book_id = ? ORDER BY book_version DESC, format ASC',
            [bookId],
          )
        : _db.select(
            'SELECT * FROM local_downloads WHERE book_id = ? AND edition_id = ? ORDER BY book_version DESC, format ASC',
            [bookId, editionId],
          );
    return rows.map(_mapRow).toList();
  }

  List<LocalDownloadRow> listByStatus(String status) {
    final rows = _db.select(
      'SELECT * FROM local_downloads WHERE status = ? ORDER BY book_id, book_version DESC',
      [status],
    );
    return rows.map(_mapRow).toList();
  }

  List<LocalDownloadRow> listAll() {
    final rows = _db.select(
      'SELECT * FROM local_downloads ORDER BY book_id, book_version DESC, format ASC',
    );
    return rows.map(_mapRow).toList();
  }

  void updateEtag({
    required String bookId,
    required String editionId,
    required String format,
    required int bookVersion,
    required String? etag,
  }) {
    _db.execute(
      '''
      UPDATE local_downloads
      SET etag = ?, last_verified_at = ?
      WHERE book_id = ? AND edition_id = ? AND format = ? AND book_version = ?
      ''',
      [etag, DateTime.now().toUtc().toIso8601String(), bookId, editionId, format, bookVersion],
    );
  }

  void markVersionInstalled({
    required String bookId,
    required String editionId,
    required int bookVersion,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      '''
      UPDATE local_downloads
      SET status = 'installed', installed_at = ?, last_verified_at = ?
      WHERE book_id = ? AND edition_id = ? AND book_version = ?
      ''',
      [now, now, bookId, editionId, bookVersion],
    );
    // Mark older installed versions as pending_gc.
    _db.execute(
      '''
      UPDATE local_downloads
      SET status = 'pending_gc', last_verified_at = ?
      WHERE book_id = ? AND edition_id = ? AND book_version < ? AND status = 'installed'
      ''',
      [now, bookId, editionId, bookVersion],
    );
  }

  void markIndexed({
    required String bookId,
    required String editionId,
    required int bookVersion,
  }) {
    _db.execute(
      '''
      UPDATE local_downloads
      SET index_state = 'indexed', last_verified_at = ?
      WHERE book_id = ? AND edition_id = ? AND format = 'unicode' AND book_version = ?
      ''',
      [DateTime.now().toUtc().toIso8601String(), bookId, editionId, bookVersion],
    );
  }

  void deleteStagingForVersion({
    required String bookId,
    required String editionId,
    required int bookVersion,
  }) {
    _db.execute(
      '''
      DELETE FROM local_downloads
      WHERE book_id = ? AND edition_id = ? AND book_version = ? AND status = 'staging'
      ''',
      [bookId, editionId, bookVersion],
    );
  }

  void deleteAllForBook(String bookId, {String? editionId}) {
    if (editionId == null) {
      _db.execute('DELETE FROM local_downloads WHERE book_id = ?', [bookId]);
    } else {
      _db.execute(
        'DELETE FROM local_downloads WHERE book_id = ? AND edition_id = ?',
        [bookId, editionId],
      );
    }
  }

  bool hasInstalledVersion(String bookId, {String? editionId}) {
    final rows = editionId == null
        ? _db.select(
            "SELECT 1 FROM local_downloads WHERE book_id = ? AND status = 'installed' LIMIT 1",
            [bookId],
          )
        : _db.select(
            "SELECT 1 FROM local_downloads WHERE book_id = ? AND edition_id = ? AND status = 'installed' LIMIT 1",
            [bookId, editionId],
          );
    return rows.isNotEmpty;
  }

  int? highestInstalledVersion(String bookId, {String? editionId}) {
    final rows = editionId == null
        ? _db.select(
            "SELECT MAX(book_version) AS v FROM local_downloads WHERE book_id = ? AND status = 'installed'",
            [bookId],
          )
        : _db.select(
            "SELECT MAX(book_version) AS v FROM local_downloads WHERE book_id = ? AND edition_id = ? AND status = 'installed'",
            [bookId, editionId],
          );
    if (rows.isEmpty) return null;
    return rows.first['v'] as int?;
  }

  LocalDownloadRow _mapRow(Row r) {
    return LocalDownloadRow(
      bookId: r['book_id'] as String,
      editionId: r['edition_id'] as String,
      format: r['format'] as String,
      bookVersion: r['book_version'] as int,
      relativePath: r['relative_path'] as String,
      compressedSizeBytes: r['compressed_size_bytes'] as int,
      installedSizeBytes: r['installed_size_bytes'] as int,
      sha256: r['sha256'] as String,
      etag: r['etag'] as String?,
      indexState: r['index_state'] as String,
      status: r['status'] as String,
      installedAt: r['installed_at'] as String,
      lastVerifiedAt: r['last_verified_at'] as String,
    );
  }

  void close() => _db.dispose();
}
