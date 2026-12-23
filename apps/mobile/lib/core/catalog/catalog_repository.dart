import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:sqlite3/sqlite3.dart';

/// Supported canonical `book_format` values (`docs/06` Section 5.4).
enum BookFormat {
  unicode('unicode', 'متن'),
  pdfOnly('pdf_only', 'PDF'),
  hybridPdfUnicode('hybrid_pdf_unicode', 'متن + PDF'),
  pdfWithTocIndex('pdf_with_toc_index', 'PDF');

  const BookFormat(this.dbValue, this.urduLabel);
  final String dbValue;
  final String urduLabel;

  static BookFormat fromDb(String value) {
    return BookFormat.values.firstWhere(
      (f) => f.dbValue == value,
      orElse: () => BookFormat.unicode,
    );
  }
}

/// Filter state for offline catalog discovery (`F-101`, `F-103`).
class CatalogFilter {
  const CatalogFilter({
    this.query = '',
    this.language,
    this.categoryId,
    this.authorId,
    this.centuryHijri,
    this.bookFormat,
    this.printVerifiedOnly = false,
    this.hideIgnored = true,
  });

  final String query;
  final String? language;
  final String? categoryId;
  final String? authorId;
  final int? centuryHijri;
  final BookFormat? bookFormat;
  final bool printVerifiedOnly;
  final bool hideIgnored;
}

/// Catalog book record combining `001_catalog.sql` metadata with fail-closed `AMD-02` attestation.
class CatalogBookRecord {
  const CatalogBookRecord({
    required this.bookId,
    required this.editionId,
    required this.version,
    required this.categoryId,
    required this.title,
    required this.language,
    required this.bookFormat,
    required this.volumeCount,
    required this.isHidden,
    required this.rightsStatus,
    required this.attestation,
    this.authorId,
    this.authorName,
    this.centuryHijri,
    this.publisherId,
    this.publisherName,
    this.editionLabel,
    this.pageCount,
    this.dbCompressedBytes,
    this.dbUncompressedBytes,
    this.dbZstSha256,
    this.dbSha256,
    this.pdfBytes,
    this.pdfSha256,
    this.sourceHash,
  });

  final String bookId;
  final String editionId;
  final int version;
  final String categoryId;
  final String title;
  final String language;
  final BookFormat bookFormat;
  final int volumeCount;
  final bool isHidden;
  final String rightsStatus;
  final BookPrintAttestation attestation;
  final String? authorId;
  final String? authorName;
  final int? centuryHijri;
  final String? publisherId;
  final String? publisherName;
  final String? editionLabel;
  final int? pageCount;
  final int? dbCompressedBytes;
  final int? dbUncompressedBytes;
  final String? dbZstSha256;
  final String? dbSha256;
  final int? pdfBytes;
  final String? pdfSha256;
  final String? sourceHash;

  /// Strict fail-closed `AMD-02` check (all 6 conditions).
  bool get isPrintVerifiedStrict => attestation.canDisplayPrintVerifiedBadge;
}

/// Optional independently verified `book_meta` provenance attestation per `(bookId, editionId)`.
class IndependentBookMetaAttestation {
  const IndependentBookMetaAttestation({
    required this.bookMetaPrintVerified,
    this.sourceHash,
  });

  final bool bookMetaPrintVerified;
  final String? sourceHash;
}

/// Offline SQLite catalog repository (`001_catalog.sql`, zero FTS5).
///
/// Enforces:
/// - Urdu-first (`ur`) priority ordering (`AGENTS.md` Rule 1).
/// - Exclusion of `is_hidden = 1` / `restricted_hidden` books from public discovery.
/// - Guest-local `ignored_books` filtering without cloud dependency (`F-101`).
/// - Fail-closed 6-condition `AMD-02` provenance (`F-103`).
class CatalogRepository {
  CatalogRepository(this._db);

  final Database _db;

  /// Queries public catalog entries from `catalog.db`.
  ///
  /// [manifestSignatureVerified] indicates whether the active `catalog.db` was
  /// installed from a verified Ed25519 manifest.
  /// [independentBookMeta] supplies independently validated `book_meta` provenance
  /// keyed by `'$bookId::$editionId'`. If absent or incomplete, `AMD-02` fails closed
  /// to `ترقيم رقمي`.
  List<CatalogBookRecord> queryCatalog({
    CatalogFilter filter = const CatalogFilter(),
    Set<String> ignoredBookIds = const {},
    bool manifestSignatureVerified = false,
    Map<String, IndependentBookMetaAttestation> independentBookMeta = const {},
  }) {
    final where = <String>[
      'b.is_hidden = 0',
      "b.rights_status != 'restricted_hidden'",
    ];
    final params = <Object?>[];

    if (filter.language != null && filter.language!.trim().isNotEmpty) {
      where.add('b.language = ?');
      params.add(filter.language!.trim());
    }
    if (filter.categoryId != null && filter.categoryId!.trim().isNotEmpty) {
      where.add('b.category_id = ?');
      params.add(filter.categoryId!.trim());
    }
    if (filter.bookFormat != null) {
      where.add('b.book_format = ?');
      params.add(filter.bookFormat!.dbValue);
    }
    if (filter.authorId != null && filter.authorId!.trim().isNotEmpty) {
      where.add('ba.author_id = ?');
      params.add(filter.authorId!.trim());
    }
    if (filter.centuryHijri != null) {
      where.add('a.century_hijri = ?');
      params.add(filter.centuryHijri);
    }

    final q = filter.query.trim();
    if (q.isNotEmpty) {
      final like = '%$q%';
      where.add(
        '(COALESCE(b.title_ur, "") LIKE ? OR COALESCE(b.title_ar, "") LIKE ? '
        'OR COALESCE(b.title_en, "") LIKE ? OR COALESCE(a.name_ur, "") LIKE ? '
        'OR COALESCE(a.name_ar, "") LIKE ? OR b.book_id LIKE ?)',
      );
      params.addAll([like, like, like, like, like, like]);
    }

    final sql = '''
      SELECT
        b.book_id,
        b.edition_id,
        b.version,
        b.category_id,
        b.publisher_id,
        COALESCE(NULLIF(b.title_ur, ''), NULLIF(b.title_ar, ''), NULLIF(b.title_en, ''), b.book_id) AS display_title,
        b.language,
        b.book_format,
        b.is_print_verified,
        b.edition_label,
        b.volume_count,
        b.page_count,
        b.db_compressed_bytes,
        b.db_uncompressed_bytes,
        b.db_zst_sha256,
        b.db_sha256,
        b.pdf_bytes,
        b.pdf_sha256,
        b.source_hash,
        b.rights_status,
        b.is_hidden,
        ba.author_id,
        COALESCE(NULLIF(a.name_ur, ''), NULLIF(a.name_ar, ''), NULLIF(a.name_en, '')) AS author_name,
        a.century_hijri,
        COALESCE(NULLIF(p.name_ur, ''), NULLIF(p.name_ar, ''), NULLIF(p.name_en, '')) AS publisher_name
      FROM books b
      LEFT JOIN book_authors ba
        ON ba.book_id = b.book_id AND ba.edition_id = b.edition_id AND ba.role = 'author'
      LEFT JOIN authors a ON a.author_id = ba.author_id
      LEFT JOIN publishers p ON p.publisher_id = b.publisher_id
      WHERE ${where.join(' AND ')}
      ORDER BY
        CASE b.language WHEN 'ur' THEN 0 WHEN 'ar' THEN 1 ELSE 2 END ASC,
        b.sort_key ASC,
        display_title ASC
    ''';

    final rows = _db.select(sql, params);
    final results = <CatalogBookRecord>[];
    final seenKeys = <String>{};

    for (final r in rows) {
      final bookId = r['book_id'] as String;
      final editionId = r['edition_id'] as String;
      final compositeKey = '$bookId::$editionId';
      if (!seenKeys.add(compositeKey)) continue;

      if (filter.hideIgnored &&
          (ignoredBookIds.contains(compositeKey) || ignoredBookIds.contains(bookId))) {
        continue;
      }

      final catalogSourceHash = r['source_hash'] as String?;
      final metaAttestation = independentBookMeta[compositeKey];
      final verifiedSourceHash = (catalogSourceHash != null &&
              catalogSourceHash.trim().isNotEmpty &&
              metaAttestation?.sourceHash != null &&
              metaAttestation!.sourceHash!.trim() == catalogSourceHash.trim())
          ? catalogSourceHash.trim()
          : null;
      final attestation = BookPrintAttestation(
        isPrintVerified: (r['is_print_verified'] as int) == 1,
        bookMetaPrintVerified: metaAttestation?.bookMetaPrintVerified ?? false,
        manifestSignatureVerified: manifestSignatureVerified,
        editionLabel: r['edition_label'] as String?,
        publisherId: r['publisher_id'] as String?,
        sourceHash: verifiedSourceHash,
      );

      if (filter.printVerifiedOnly && !attestation.canDisplayPrintVerifiedBadge) {
        continue;
      }

      results.add(
        CatalogBookRecord(
          bookId: bookId,
          editionId: editionId,
          version: r['version'] as int,
          categoryId: r['category_id'] as String,
          title: r['display_title'] as String,
          language: r['language'] as String,
          bookFormat: BookFormat.fromDb(r['book_format'] as String),
          volumeCount: r['volume_count'] as int,
          isHidden: (r['is_hidden'] as int) == 1,
          rightsStatus: r['rights_status'] as String,
          attestation: attestation,
          authorId: r['author_id'] as String?,
          authorName: r['author_name'] as String?,
          centuryHijri: r['century_hijri'] as int?,
          publisherId: r['publisher_id'] as String?,
          publisherName: r['publisher_name'] as String?,
          editionLabel: r['edition_label'] as String?,
          pageCount: r['page_count'] as int?,
          dbCompressedBytes: r['db_compressed_bytes'] as int?,
          dbUncompressedBytes: r['db_uncompressed_bytes'] as int?,
          dbZstSha256: r['db_zst_sha256'] as String?,
          dbSha256: r['db_sha256'] as String?,
          pdfBytes: r['pdf_bytes'] as int?,
          pdfSha256: r['pdf_sha256'] as String?,
          sourceHash: catalogSourceHash,
        ),
      );
    }

    return results;
  }

  /// Returns whether a book is allowed to start a new download (hidden/restricted books are blocked).
  bool canStartDownload(String bookId, String editionId) {
    final rows = _db.select(
      'SELECT is_hidden, rights_status FROM books WHERE book_id = ? AND edition_id = ? LIMIT 1',
      [bookId, editionId],
    );
    if (rows.isEmpty) return false;
    final isHidden = (rows.first['is_hidden'] as int) == 1;
    final rights = rows.first['rights_status'] as String;
    return !isHidden && rights != 'restricted_hidden';
  }
}
