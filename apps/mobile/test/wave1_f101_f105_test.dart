import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/catalog/catalog_repository.dart';
import 'package:maktabatul_kabeer/core/catalog/manifest_refresh_service.dart';
import 'package:maktabatul_kabeer/core/downloads/download_manager.dart';
import 'package:maktabatul_kabeer/core/downloads/local_downloads_db.dart';
import 'package:maktabatul_kabeer/core/downloads/resumable_installer.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:sqlite3/sqlite3.dart';

class _FakeManifestFetcher implements CatalogManifestFetcher {
  _FakeManifestFetcher(this.manifest);
  SignedCatalogManifest manifest;

  @override
  Future<SignedCatalogManifest> fetchLatestManifest() async => manifest;
}

class _FakeSignatureVerifier implements ManifestSignatureVerifier {
  _FakeSignatureVerifier({this.failure, this.throwOnVerify = false});
  ManifestVerificationFailure? failure;
  final bool throwOnVerify;

  @override
  Future<ManifestVerificationResult> verify({
    required SignedCatalogManifest manifest,
    required int nowUnix,
    required int highestVerifiedVersion,
  }) async {
    if (throwOnVerify) {
      throw StateError('test verifier failure');
    }
    if (failure != null) {
      return ManifestVerificationResult.invalid(failure);
    }
    return const ManifestVerificationResult.valid();
  }
}

class _FakeChunkedDownloader implements ChunkedDownloader {
  @override
  Future<void> downloadRange({
    required Uri url,
    required File partFile,
    required int resumeOffset,
  }) async {
    await partFile.writeAsBytes(List<int>.filled(64, 1));
  }
}

class _FakeArtifactVerifier implements ArtifactVerifier {
  _FakeArtifactVerifier({this.shaMap = const {}});

  final Map<String, String> shaMap;

  @override
  Future<String> sha256File(File file) async {
    final name = file.uri.pathSegments.last;
    return shaMap[name] ?? 'ok-sha';
  }

  @override
  Future<void> decompressZstd(File sourceZst, File targetDb) async {
    await targetDb.writeAsBytes(List<int>.filled(128, 2));
  }

  @override
  Future<bool> pragmaQuickCheck(File dbFile) async => true;
}

class _FakeRangeHttpClient implements RangeHttpClient {
  _FakeRangeHttpClient(this.handler);
  final Future<RangeHttpResponse> Function(
    Uri url,
    int resumeOffset,
    String? ifRangeEtag,
  )
  handler;

  int lastResumeOffset = -1;
  String? lastIfRangeEtag;

  @override
  Future<RangeHttpResponse> fetchRange({
    required Uri url,
    required int resumeOffset,
    String? ifRangeEtag,
  }) {
    lastResumeOffset = resumeOffset;
    lastIfRangeEtag = ifRangeEtag;
    return handler(url, resumeOffset, ifRangeEtag);
  }
}

class _FakeIndexBridge implements BookIndexBridge {
  final List<String> indexedBooks = [];
  final List<String> deletedBooks = [];

  @override
  Future<void> indexBook({
    required String bookId,
    required String editionId,
    required int version,
    required File bookDbFile,
  }) async {
    indexedBooks.add('$bookId:$editionId:$version');
  }

  @override
  Future<void> deleteBook(String bookId) async {
    deletedBooks.add(bookId);
  }
}

Database _createCatalogDb() {
  final db = sqlite3.openInMemory();
  db.execute('''
    CREATE TABLE books (
      book_id TEXT NOT NULL,
      edition_id TEXT NOT NULL,
      version INTEGER NOT NULL,
      category_id TEXT NOT NULL,
      publisher_id TEXT,
      title_ur TEXT,
      title_ar TEXT,
      title_en TEXT,
      language TEXT NOT NULL,
      book_format TEXT NOT NULL,
      is_print_verified INTEGER NOT NULL DEFAULT 0,
      edition_label TEXT,
      volume_count INTEGER NOT NULL DEFAULT 1,
      page_count INTEGER,
      db_compressed_bytes INTEGER,
      db_uncompressed_bytes INTEGER,
      db_sha256 TEXT,
      pdf_bytes INTEGER,
      pdf_sha256 TEXT,
      rights_status TEXT NOT NULL DEFAULT 'public',
      is_hidden INTEGER NOT NULL DEFAULT 0,
      sort_key INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (book_id, edition_id)
    );
    CREATE TABLE authors (
      author_id TEXT PRIMARY KEY,
      name_ur TEXT,
      name_ar TEXT,
      name_en TEXT,
      century_hijri INTEGER
    );
    CREATE TABLE book_authors (
      book_id TEXT NOT NULL,
      edition_id TEXT NOT NULL,
      author_id TEXT NOT NULL,
      role TEXT NOT NULL
    );
    CREATE TABLE publishers (
      publisher_id TEXT PRIMARY KEY,
      name_ur TEXT,
      name_ar TEXT,
      name_en TEXT
    );
  ''');
  // Keep this fixture compatible with the evolving catalog artifact metadata
  // selected by CatalogRepository while preserving the positional test rows.
  db.execute('ALTER TABLE books ADD COLUMN db_zst_sha256 TEXT');
  db.execute('ALTER TABLE books ADD COLUMN source_hash TEXT');
  return db;
}

void main() {
  group('F-101 Catalog Discovery, Filters, Hidden Books & Guest Ignore', () {
    test(
      'AC #1: filters by Urdu, Author, Format with Urdu-first RTL order',
      () {
        final db = _createCatalogDb();
        addTearDown(db.dispose);
        db.execute('''
        INSERT INTO authors VALUES ('a1', 'مولانا مودودی', NULL, NULL, 14);
        INSERT INTO authors VALUES ('a2', 'ابن کثیر', NULL, NULL, 8);
        INSERT INTO publishers VALUES ('p1', 'مکتبہ کبیر', NULL, NULL);
        INSERT INTO books VALUES
          ('b_ar', 'e1', 1, 'tafsir', 'p1', 'تفسیر عربی', NULL, NULL, 'ar', 'unicode', 0, 'طبع اول', 1, 100, 10, 20, 's1', NULL, NULL, 'public', 0, 1, NULL, NULL),
          ('b_ur_uni', 'e1', 1, 'tafsir', 'p1', 'تفہیم القرآن', NULL, NULL, 'ur', 'unicode', 1, 'طبع اول', 6, 500, 10, 20, 's2', NULL, NULL, 'public', 0, 2, NULL, NULL),
          ('b_ur_pdf', 'e1', 1, 'tafsir', 'p1', 'سیرت PDF', NULL, NULL, 'ur', 'pdf_only', 0, 'طبع اول', 1, 200, NULL, NULL, NULL, 50, 'ps1', 'public', 0, 3, NULL, NULL);
        INSERT INTO book_authors VALUES
          ('b_ar', 'e1', 'a2', 'author'),
          ('b_ur_uni', 'e1', 'a1', 'author'),
          ('b_ur_pdf', 'e1', 'a1', 'author');
      ''');

        final repo = CatalogRepository(db);
        final all = repo.queryCatalog();
        expect(all.first.bookId, 'b_ur_uni');
        expect(all.last.bookId, 'b_ar');

        final filtered = repo.queryCatalog(
          filter: const CatalogFilter(
            language: 'ur',
            authorId: 'a1',
            bookFormat: BookFormat.unicode,
          ),
        );
        expect(filtered.map((b) => b.bookId).toList(), ['b_ur_uni']);
      },
    );

    test('AC #2: Guest-local ignored_books hides ignored book offline', () {
      final db = _createCatalogDb();
      final userDb = LocalUserDatabase.inMemory();
      addTearDown(() {
        db.dispose();
        userDb.close();
      });

      db.execute('''
        INSERT INTO books VALUES
          ('b1', 'e1', 1, 'fiqh', 'p1', 'کتاب اول', NULL, NULL, 'ur', 'unicode', 0, 'ed1', 1, 100, 10, 20, 's1', NULL, NULL, 'public', 0, 1, NULL, NULL),
          ('b2', 'e1', 1, 'fiqh', 'p1', 'کتاب دوم', NULL, NULL, 'ur', 'unicode', 0, 'ed1', 1, 100, 10, 20, 's2', NULL, NULL, 'public', 0, 2, NULL, NULL);
      ''');

      userDb.ignoreBook('b1');
      final repo = CatalogRepository(db);
      final visible = repo.queryCatalog(
        filter: const CatalogFilter(hideIgnored: true),
        ignoredBookIds: userDb.listIgnoredBookIds(),
      );
      expect(visible.map((b) => b.bookId).toList(), ['b2']);
    });

    test(
      'AC #3: is_hidden = 1 hides book without deleting installed binary',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('mk_f101_');
        addTearDown(() => tempDir.delete(recursive: true));

        final installedFile = File(
          '${tempDir.path}/books/b_hidden/e1/v1/book.db',
        );
        await installedFile.parent.create(recursive: true);
        await installedFile.writeAsString('installed-binary');

        final db = _createCatalogDb();
        addTearDown(db.dispose);
        db.execute('''
        INSERT INTO books VALUES
          ('b_hidden', 'e1', 1, 'fiqh', 'p1', 'مخفی کتاب', NULL, NULL, 'ur', 'unicode', 0, 'ed1', 1, 100, 10, 20, 's1', NULL, NULL, 'public', 1, 1, NULL, NULL);
      ''');

        final repo = CatalogRepository(db);
        expect(repo.queryCatalog(), isEmpty);
        expect(repo.canStartDownload('b_hidden', 'e1'), isFalse);
        expect(await installedFile.exists(), isTrue);
      },
    );
  });

  group('F-102 Signed Catalog Manifest Refresh & Atomic Swap', () {
    test(
      'AC #1: valid newer manifest atomically replaces catalog.db',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('mk_f102_ok_');
        addTearDown(() => tempDir.delete(recursive: true));
        final target = File('${tempDir.path}/catalog.db');
        await target.writeAsString('old-catalog');

        final service = SignedCatalogRefreshService(
          fetcher: _FakeManifestFetcher(
            SignedCatalogManifest(
              canonicalPayloadBytes: const [1, 2, 3],
              envelope: const ManifestSignatureEnvelope(
                keyId: 'k1',
                algorithm: 'Ed25519',
                manifestVersion: 2,
                publishedAtUnix: 1000,
                expiresAtUnix: 5000,
                payloadSha256: 'p',
                signatureB64: 'sig',
              ),
              catalogDbUrl: Uri.parse('https://example.com/catalog.db.zst'),
              expectedZstSha256: 'zst-ok',
              expectedDbSha256: 'db-ok',
            ),
          ),
          signatureVerifier: _FakeSignatureVerifier(),
          downloader: _FakeChunkedDownloader(),
          artifactVerifier: _FakeArtifactVerifier(
            shaMap: const {
              'catalog.db.zst.part': 'zst-ok',
              'catalog.db.tmp': 'db-ok',
            },
          ),
          clockUnixSeconds: () => 2000,
        );

        final outcome = await service.refreshCatalog(
          stagingDir: Directory('${tempDir.path}/staging'),
          targetCatalogDb: target,
          highestVerifiedVersion: 1,
        );

        expect(outcome.succeeded, isTrue);
        expect(outcome.highestVerifiedVersion, 2);
        expect(outcome.finalState, CatalogRefreshState.cachedReady);
        expect(await target.length(), 128);
      },
    );

    test('AC #2: rollback, expired, revoked kid, or tampered sig rejects & keeps previous', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f102_rej_');
      addTearDown(() => tempDir.delete(recursive: true));
      final target = File('${tempDir.path}/catalog.db');
      await target.writeAsString('previous-catalog');

      final cases = [
        (
          version: 1,
          expires: 5000,
          failure: null,
          expected: ManifestVerificationFailure.rollbackRejected,
        ),
        (
          version: 2,
          expires: 2000,
          failure: null,
          expected: ManifestVerificationFailure.expired,
        ),
        (
          version: 2,
          expires: 5000,
          failure: ManifestVerificationFailure.revokedKey,
          expected: ManifestVerificationFailure.revokedKey,
        ),
        (
          version: 2,
          expires: 5000,
          failure: ManifestVerificationFailure.invalidSignature,
          expected: ManifestVerificationFailure.invalidSignature,
        ),
      ];

      for (final c in cases) {
        final service = SignedCatalogRefreshService(
          fetcher: _FakeManifestFetcher(
            SignedCatalogManifest(
              canonicalPayloadBytes: const [1],
              envelope: ManifestSignatureEnvelope(
                keyId: 'k1',
                algorithm: 'Ed25519',
                manifestVersion: c.version,
                publishedAtUnix: 1000,
                expiresAtUnix: c.expires,
                payloadSha256: 'p',
                signatureB64: 'sig',
              ),
              catalogDbUrl: Uri.parse('https://example.com/catalog.db.zst'),
              expectedZstSha256: 'z',
              expectedDbSha256: 'd',
            ),
          ),
          signatureVerifier: _FakeSignatureVerifier(failure: c.failure),
          downloader: _FakeChunkedDownloader(),
          artifactVerifier: _FakeArtifactVerifier(),
          clockUnixSeconds: () => 2000,
        );

        final outcome = await service.refreshCatalog(
          stagingDir: Directory('${tempDir.path}/staging'),
          targetCatalogDb: target,
          highestVerifiedVersion: 1,
        );

        expect(outcome.succeeded, isFalse);
        expect(outcome.verificationFailure, c.expected);
        expect(
          outcome.userMessageUrdu,
          SignedCatalogRefreshService.urduRefreshErrorMessage,
        );
        expect(
          service.transitionLog,
          contains(CatalogRefreshState.rejectedKeepPrevious),
        );
        expect(await target.readAsString(), 'previous-catalog');
      }
    });

    test('AC #2: verifier exceptions fail closed and preserve the cached catalog', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f102_throw_');
      addTearDown(() => tempDir.delete(recursive: true));
      final target = File('${tempDir.path}/catalog.db');
      await target.writeAsString('previous-catalog');

      final service = SignedCatalogRefreshService(
        fetcher: _FakeManifestFetcher(
          SignedCatalogManifest(
            canonicalPayloadBytes: const [1],
            envelope: const ManifestSignatureEnvelope(
              keyId: 'k1',
              algorithm: 'Ed25519',
              manifestVersion: 2,
              publishedAtUnix: 1000,
              expiresAtUnix: 5000,
              payloadSha256: 'p',
              signatureB64: 'sig',
            ),
            catalogDbUrl: Uri.parse('https://example.com/catalog.db.zst'),
            expectedZstSha256: 'z',
            expectedDbSha256: 'd',
          ),
        ),
        signatureVerifier: _FakeSignatureVerifier(throwOnVerify: true),
        downloader: _FakeChunkedDownloader(),
        artifactVerifier: _FakeArtifactVerifier(),
        clockUnixSeconds: () => 2000,
      );

      final outcome = await service.refreshCatalog(
        stagingDir: Directory('${tempDir.path}/staging'),
        targetCatalogDb: target,
        highestVerifiedVersion: 1,
      );

      expect(outcome.succeeded, isFalse);
      expect(outcome.verificationFailure, ManifestVerificationFailure.invalidSignature);
      expect(outcome.errorDetail, contains('test verifier failure'));
      expect(await target.readAsString(), 'previous-catalog');
    });
  });

  group('F-103 Fail-Closed 6-Condition AMD-02 Provenance', () {
    test('AC #1 & #2: passes only when all 6 conditions hold and respects printVerifiedOnly', () {
      final db = _createCatalogDb();
      addTearDown(db.dispose);
      db.execute('''
        INSERT INTO books VALUES
          ('b_full', 'e1', 1, 'hadith', 'pub1', 'صحیح بخاری', NULL, NULL, 'ar', 'unicode', 1, 'طبع قدیم', 1, 100, 10, 20, 's1', NULL, NULL, 'public', 0, 1, NULL, 'abc123'),
          ('b_partial', 'e1', 1, 'hadith', 'pub1', 'کتاب ناقص', NULL, NULL, 'ar', 'unicode', 1, 'طبع قدیم', 1, 100, 10, 20, 's2', NULL, NULL, 'public', 0, 2, NULL, 'def456');
      ''');

      final repo = CatalogRepository(db);
      final meta = {
        'b_full::e1': const IndependentBookMetaAttestation(
          bookMetaPrintVerified: true,
          sourceHash: 'abc123',
        ),
        'b_partial::e1': const IndependentBookMetaAttestation(
          bookMetaPrintVerified: true,
          sourceHash: null,
        ),
      };

      final all = repo.queryCatalog(
        manifestSignatureVerified: true,
        independentBookMeta: meta,
      );
      expect(
        all.firstWhere((b) => b.bookId == 'b_full').isPrintVerifiedStrict,
        isTrue,
      );
      expect(
        all.firstWhere((b) => b.bookId == 'b_partial').isPrintVerifiedStrict,
        isFalse,
      );

      final verifiedOnly = repo.queryCatalog(
        filter: const CatalogFilter(printVerifiedOnly: true),
        manifestSignatureVerified: true,
        independentBookMeta: meta,
      );
      expect(verifiedOnly.map((b) => b.bookId).toList(), ['b_full']);
    });
  });

  group('F-104 Download Manager & F-105 Removal', () {
    test('AC #1: blocks download pre-flight when free disk is below RequiredFreeDiskBytes', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f104_disk_');
      final dlDb = LocalDownloadsDatabase.inMemory();
      addTearDown(() async {
        dlDb.close();
        await tempDir.delete(recursive: true);
      });

      final manager = BookDownloadManager(
        rootDir: tempDir,
        downloadsDb: dlDb,
        httpClient: _FakeRangeHttpClient(
          (_, _, _) async =>
              const RangeHttpResponse(statusCode: 200, bodyBytes: []),
        ),
        verifier: _FakeArtifactVerifier(),
        indexBridge: _FakeIndexBridge(),
      );

      final spec = BookDownloadSpec(
        bookId: 'b1',
        editionId: 'e1',
        version: 1,
        bookFormat: BookFormat.unicode,
        dbArtifact: DownloadArtifactSpec(
          format: 'unicode',
          url: Uri.parse('https://example.com/b1.db.zst'),
          compressedBytes: 1000,
          uncompressedBytes: 2000,
          expectedSha256: 'db-sha',
          expectedZstSha256: 'zst-sha',
        ),
      );

      final outcome = await manager.downloadBook(
        spec: spec,
        availableFreeDiskBytes: 1024,
      );

      expect(outcome.succeeded, isFalse);
      expect(outcome.finalState, BookDownloadState.notInstalled);
      expect(
        outcome.userMessageUrdu,
        BookDownloadManager.urduInsufficientDiskMessage,
      );
    });

    test('AC #2: ETag mismatch on 206 discards stale .part and restarts from byte 0', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f104_etag_');
      final dlDb = LocalDownloadsDatabase.inMemory();
      addTearDown(() async {
        dlDb.close();
        await tempDir.delete(recursive: true);
      });

      final staging = Directory('${tempDir.path}/staging/b1_e1_v1');
      await staging.create(recursive: true);
      await File('${staging.path}/book.db.zst.part')
          .writeAsBytes([1, 2, 3, 4, 5]);
      dlDb.upsertDownload(
        const LocalDownloadRow(
          bookId: 'b1',
          editionId: 'e1',
          format: 'unicode',
          bookVersion: 1,
          relativePath: 'books/b1/e1/v1/book.db.zst',
          compressedSizeBytes: 10,
          installedSizeBytes: 20,
          sha256: 'db-sha',
          etag: '"etag-A"',
          indexState: 'pending',
          status: 'staging',
          installedAt: '2026-01-01T00:00:00Z',
          lastVerifiedAt: '2026-01-01T00:00:00Z',
        ),
      );

      final client = _FakeRangeHttpClient((_, offset, _) async {
        if (offset > 0) {
          return const RangeHttpResponse(
            statusCode: 206,
            bodyBytes: [9, 9],
            etag: '"etag-B"',
            contentRange: 'bytes 5-6/10',
          );
        }
        return const RangeHttpResponse(
          statusCode: 200,
          bodyBytes: [10, 20, 30],
          etag: '"etag-B"',
        );
      });

      final manager = BookDownloadManager(
        rootDir: tempDir,
        downloadsDb: dlDb,
        httpClient: client,
        verifier: _FakeArtifactVerifier(
          shaMap: const {
            'book.db.zst.part': 'zst-sha',
            'book.db.tmp': 'db-sha',
          },
        ),
        indexBridge: _FakeIndexBridge(),
        osSafetyMarginBytes: 0,
      );

      final outcome = await manager.downloadBook(
        spec: BookDownloadSpec(
          bookId: 'b1',
          editionId: 'e1',
          version: 1,
          bookFormat: BookFormat.unicode,
          dbArtifact: DownloadArtifactSpec(
            format: 'unicode',
            url: Uri.parse('https://example.com/b1.db.zst'),
            compressedBytes: 10,
            uncompressedBytes: 20,
            expectedSha256: 'db-sha',
            expectedZstSha256: 'zst-sha',
          ),
        ),
        availableFreeDiskBytes: 1000000,
      );

      expect(outcome.succeeded, isTrue);
      expect(outcome.restartedFromZero, isTrue);
    });

    test(
      'AC #3: update cancel cleans staging and preserves installed v1',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'mk_f104_cancel_',
        );
        final dlDb = LocalDownloadsDatabase.inMemory();
        addTearDown(() async {
          dlDb.close();
          await tempDir.delete(recursive: true);
        });

        dlDb.upsertDownload(
          const LocalDownloadRow(
            bookId: 'b1',
            editionId: 'e1',
            format: 'unicode',
            bookVersion: 1,
            relativePath: 'books/b1/e1/v1/book.db',
            compressedSizeBytes: 10,
            installedSizeBytes: 20,
            sha256: 'db-v1',
            indexState: 'indexed',
            status: 'installed',
            installedAt: '2026-01-01T00:00:00Z',
            lastVerifiedAt: '2026-01-01T00:00:00Z',
          ),
        );
        final v2Staging = Directory('${tempDir.path}/staging/b1_e1_v2');
        await v2Staging.create(recursive: true);
        await File('${v2Staging.path}/book.db.zst.part').writeAsBytes([1, 2]);

        final manager = BookDownloadManager(
          rootDir: tempDir,
          downloadsDb: dlDb,
          httpClient: _FakeRangeHttpClient(
            (_, _, _) async =>
                const RangeHttpResponse(statusCode: 200, bodyBytes: []),
          ),
          verifier: _FakeArtifactVerifier(),
          indexBridge: _FakeIndexBridge(),
        );

        final outcome = await manager.cancelDownload(
          bookId: 'b1',
          editionId: 'e1',
          version: 2,
        );
        expect(outcome.finalState, BookDownloadState.installed);
        expect(outcome.installedVersion, 1);
        expect(await v2Staging.exists(), isFalse);
      },
    );

    test(
      'AC #4: post-rename pre-DB-commit crash reconciles cleanly on startup',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('mk_f104_crash_');
        final dlDb = LocalDownloadsDatabase.inMemory();
        final idx = _FakeIndexBridge();
        addTearDown(() async {
          dlDb.close();
          await tempDir.delete(recursive: true);
        });

        final manager = BookDownloadManager(
          rootDir: tempDir,
          downloadsDb: dlDb,
          httpClient: _FakeRangeHttpClient(
            (_, _, _) async => const RangeHttpResponse(
              statusCode: 200,
              bodyBytes: [1, 2, 3],
              etag: '"e1"',
            ),
          ),
          verifier: _FakeArtifactVerifier(
            shaMap: const {
              'book.db.zst.part': 'zst-sha',
              'book.db.tmp': 'db-sha',
              'book.db': 'db-sha',
            },
          ),
          indexBridge: idx,
          osSafetyMarginBytes: 0,
        );

        final crashOutcome = await manager.downloadBook(
          spec: BookDownloadSpec(
            bookId: 'b_crash',
            editionId: 'e1',
            version: 1,
            bookFormat: BookFormat.unicode,
            dbArtifact: DownloadArtifactSpec(
              format: 'unicode',
              url: Uri.parse('https://example.com/b.db.zst'),
              compressedBytes: 10,
              uncompressedBytes: 20,
              expectedSha256: 'db-sha',
              expectedZstSha256: 'zst-sha',
            ),
          ),
          availableFreeDiskBytes: 1000000,
          simulateCrashAfterRename: true,
        );
        expect(crashOutcome.succeeded, isFalse);

        final report = await manager.reconcileOnStartup();
        expect(report.reconciledToInstalled, contains('b_crash::e1::1'));
        expect(report.reindexedBooks, contains('b_crash::e1::1'));
        expect(dlDb.highestInstalledVersion('b_crash', editionId: 'e1'), 1);
        expect(idx.indexedBooks, contains('b_crash:e1:1'));
      },
    );

    test('AC #5: resumes from 60% offset on valid 206 Partial Content with matching ETag', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f104_206_');
      final dlDb = LocalDownloadsDatabase.inMemory();
      addTearDown(() async {
        dlDb.close();
        await tempDir.delete(recursive: true);
      });

      final staging = Directory('${tempDir.path}/staging/b_res_e1_v1');
      await staging.create(recursive: true);
      await File('${staging.path}/book.db.zst.part')
          .writeAsBytes([1, 2, 3, 4, 5, 6]);
      dlDb.upsertDownload(
        const LocalDownloadRow(
          bookId: 'b_res',
          editionId: 'e1',
          format: 'unicode',
          bookVersion: 1,
          relativePath: 'books/b_res/e1/v1/book.db.zst',
          compressedSizeBytes: 10,
          installedSizeBytes: 20,
          sha256: 'db-sha',
          etag: '"etag-60"',
          indexState: 'pending',
          status: 'staging',
          installedAt: '2026-01-01T00:00:00Z',
          lastVerifiedAt: '2026-01-01T00:00:00Z',
        ),
      );

      final client = _FakeRangeHttpClient((_, offset, ifRange) async {
        return const RangeHttpResponse(
          statusCode: 206,
          bodyBytes: [7, 8, 9, 10],
          etag: '"etag-60"',
          contentRange: 'bytes 6-9/10',
        );
      });

      final manager = BookDownloadManager(
        rootDir: tempDir,
        downloadsDb: dlDb,
        httpClient: client,
        verifier: _FakeArtifactVerifier(
          shaMap: const {
            'book.db.zst.part': 'zst-sha',
            'book.db.tmp': 'db-sha',
          },
        ),
        indexBridge: _FakeIndexBridge(),
        osSafetyMarginBytes: 0,
      );

      final outcome = await manager.downloadBook(
        spec: BookDownloadSpec(
          bookId: 'b_res',
          editionId: 'e1',
          version: 1,
          bookFormat: BookFormat.unicode,
          dbArtifact: DownloadArtifactSpec(
            format: 'unicode',
            url: Uri.parse('https://example.com/b1.db.zst'),
            compressedBytes: 10,
            uncompressedBytes: 20,
            expectedSha256: 'db-sha',
            expectedZstSha256: 'zst-sha',
          ),
        ),
        availableFreeDiskBytes: 1000000,
      );

      expect(outcome.succeeded, isTrue);
      expect(outcome.resumedFromOffset, 6);
      expect(outcome.restartedFromZero, isFalse);
      expect(client.lastIfRangeEtag, '"etag-60"');
    });

    test('pdf_only downloads and verifies without db_artifact', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f104_pdf_');
      final dlDb = LocalDownloadsDatabase.inMemory();
      addTearDown(() async {
        dlDb.close();
        await tempDir.delete(recursive: true);
      });

      final manager = BookDownloadManager(
        rootDir: tempDir,
        downloadsDb: dlDb,
        httpClient: _FakeRangeHttpClient(
          (_, _, _) async => const RangeHttpResponse(
            statusCode: 200,
            bodyBytes: [1, 2, 3],
            etag: '"pdf1"',
          ),
        ),
        verifier: _FakeArtifactVerifier(
          shaMap: const {'book.pdf.tmp': 'pdf-sha'},
        ),
        indexBridge: _FakeIndexBridge(),
        osSafetyMarginBytes: 0,
      );

      final outcome = await manager.downloadBook(
        spec: BookDownloadSpec(
          bookId: 'b_pdf',
          editionId: 'e1',
          version: 1,
          bookFormat: BookFormat.pdfOnly,
          pdfArtifact: DownloadArtifactSpec(
            format: 'pdf',
            url: Uri.parse('https://example.com/b_pdf.pdf'),
            compressedBytes: 3,
            uncompressedBytes: 3,
            expectedSha256: 'pdf-sha',
          ),
        ),
        availableFreeDiskBytes: 1000000,
      );

      expect(outcome.succeeded, isTrue);
      expect(outcome.finalState, BookDownloadState.installed);
      expect(
        await File('${tempDir.path}/books/b_pdf/e1/v1/book.pdf').exists(),
        isTrue,
      );
    });

    test('F-105 AC #1: removeInstalledBook deletes binaries & index while keeping user_data intact', () async {
      final tempDir = await Directory.systemTemp.createTemp('mk_f105_');
      final dlDb = LocalDownloadsDatabase.inMemory();
      final userDb = LocalUserDatabase.inMemory();
      final idx = _FakeIndexBridge();
      addTearDown(() async {
        dlDb.close();
        userDb.close();
        await tempDir.delete(recursive: true);
      });

      final bookDir = Directory('${tempDir.path}/books/b_del/e1/v1');
      await bookDir.create(recursive: true);
      await File('${bookDir.path}/book.db').writeAsString('db');
      await File('${bookDir.path}/book.pdf').writeAsString('pdf');

      userDb.addBookmark(
        const BookmarkRow(id: 'bm1', bookId: 'b_del', volume: 1, page: 10),
      );
      userDb.addBookmark(
        const BookmarkRow(id: 'bm2', bookId: 'b_del', volume: 1, page: 20),
      );

      final manager = BookDownloadManager(
        rootDir: tempDir,
        downloadsDb: dlDb,
        httpClient: _FakeRangeHttpClient(
          (_, _, _) async =>
              const RangeHttpResponse(statusCode: 200, bodyBytes: []),
        ),
        verifier: _FakeArtifactVerifier(),
        indexBridge: idx,
      );

      final outcome = await manager.removeInstalledBook(
        bookId: 'b_del',
        editionId: 'e1',
      );
      expect(outcome.succeeded, isTrue);
      expect(outcome.finalState, BookDownloadState.notInstalled);
      expect(await bookDir.exists(), isFalse);
      expect(idx.deletedBooks, ['b_del']);
      expect(userDb.listBookmarks(bookId: 'b_del').length, 2);
    });
  });
}
