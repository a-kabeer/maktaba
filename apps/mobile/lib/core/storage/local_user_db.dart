import 'package:sqlite3/sqlite3.dart';

class BookmarkRow {
  const BookmarkRow({
    required this.id,
    required this.bookId,
    required this.volume,
    required this.page,
    this.label,
  });

  final String id;
  final String bookId;
  final int volume;
  final int page;
  final String? label;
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
  LocalUserDatabase._(this._db) {
    _initSchema();
  }

  factory LocalUserDatabase.open(String path) =>
      LocalUserDatabase._(sqlite3.open(path));

  factory LocalUserDatabase.inMemory() =>
      LocalUserDatabase._(sqlite3.openInMemory());

  final Database _db;

  void _initSchema() {
    _db.execute('PRAGMA journal_mode = WAL;');
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS bookmarks (
        id         TEXT PRIMARY KEY,
        book_id    TEXT NOT NULL,
        volume     INTEGER NOT NULL,
        page       INTEGER NOT NULL,
        label      TEXT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_bm_book_page ON bookmarks(book_id, volume, page);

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
    ''');
  }

  void addBookmark(BookmarkRow bm) {
    _db.execute(
      '''
      INSERT OR REPLACE INTO bookmarks (id, book_id, volume, page, label, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ''',
      [bm.id, bm.bookId, bm.volume, bm.page, bm.label, DateTime.now().millisecondsSinceEpoch],
    );
  }

  List<BookmarkRow> listBookmarks({String? bookId}) {
    final ResultSet rows = bookId == null
        ? _db.select('SELECT id, book_id, volume, page, label FROM bookmarks ORDER BY created_at DESC')
        : _db.select(
            'SELECT id, book_id, volume, page, label FROM bookmarks WHERE book_id = ? ORDER BY volume, page',
            [bookId],
          );
    return rows
        .map(
          (r) => BookmarkRow(
            id: r['id'] as String,
            bookId: r['book_id'] as String,
            volume: r['volume'] as int,
            page: r['page'] as int,
            label: r['label'] as String?,
          ),
        )
        .toList();
  }

  void removeBookmark(String id) {
    _db.execute('DELETE FROM bookmarks WHERE id = ?', [id]);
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
    final rows = _db.select('SELECT value FROM app_settings WHERE key = ?', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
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

  void close() => _db.dispose();
}
