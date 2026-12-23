import 'dart:async';
import 'dart:io';

import 'package:maktabatul_kabeer/core/catalog/catalog_repository.dart';
import 'package:maktabatul_kabeer/core/downloads/local_downloads_db.dart';
import 'package:maktabatul_kabeer/core/downloads/resumable_installer.dart';

/// Download lifecycle states (`docs/08` Domain 2.4, `F-104`, `F-105`).
enum BookDownloadState {
  notInstalled,
  queued,
  downloading,
  paused,
  verifying,
  indexing,
  installed,
  cancelled,
  corrupt,
}

/// Single artifact descriptor (compressed `.db.zst` or raw `.pdf`).
class DownloadArtifactSpec {
  const DownloadArtifactSpec({
    required this.format,
    required this.url,
    required this.compressedBytes,
    required this.uncompressedBytes,
    required this.expectedSha256,
    this.expectedZstSha256,
  });

  /// `'unicode'` (SQLite DB) or `'pdf'` (companion/standalone PDF).
  final String format;
  final Uri url;
  final int compressedBytes;
  final int uncompressedBytes;

  /// Expected SHA-256 of the final installed file (`book.db` or `book.pdf`).
  final String expectedSha256;

  /// Expected SHA-256 of the compressed `.db.zst` transfer (required for `'unicode'`).
  final String? expectedZstSha256;
}

/// Complete book download request covering DB and/or PDF artifacts.
///
/// When [bookFormat] is [BookFormat.pdfOnly], [dbArtifact] is optional/nullable
/// so standalone PDFs download and verify independently.
class BookDownloadSpec {
  const BookDownloadSpec({
    required this.bookId,
    required this.editionId,
    required this.version,
    required this.bookFormat,
    this.dbArtifact,
    this.pdfArtifact,
  });

  final String bookId;
  final String editionId;
  final int version;
  final BookFormat bookFormat;
  final DownloadArtifactSpec? dbArtifact;
  final DownloadArtifactSpec? pdfArtifact;

  bool get requiresDb =>
      bookFormat == BookFormat.unicode ||
      bookFormat == BookFormat.hybridPdfUnicode ||
      (bookFormat == BookFormat.pdfWithTocIndex && dbArtifact != null);

  bool get requiresPdf =>
      bookFormat == BookFormat.pdfOnly ||
      bookFormat == BookFormat.hybridPdfUnicode ||
      bookFormat == BookFormat.pdfWithTocIndex;

  bool get isUnicodeIndexable =>
      bookFormat == BookFormat.unicode ||
      bookFormat == BookFormat.hybridPdfUnicode;

  List<RestoreArtifactSize> toRestoreArtifactSizes() {
    final items = <RestoreArtifactSize>[];
    if (requiresDb && dbArtifact != null) {
      items.add(
        RestoreArtifactSize(
          compressedBytes: dbArtifact!.compressedBytes,
          uncompressedBytes: dbArtifact!.uncompressedBytes,
          isUnicode: isUnicodeIndexable,
        ),
      );
    }
    if (requiresPdf && pdfArtifact != null) {
      items.add(
        RestoreArtifactSize(
          compressedBytes: pdfArtifact!.compressedBytes,
          uncompressedBytes: pdfArtifact!.uncompressedBytes,
          isUnicode: false,
        ),
      );
    }
    return items;
  }
}

/// Response returned by [RangeHttpClient.fetchRange].
class RangeHttpResponse {
  const RangeHttpResponse({
    required this.statusCode,
    required this.bodyBytes,
    this.etag,
    this.contentRange,
  });

  final int statusCode;
  final List<int> bodyBytes;
  final String? etag;
  final String? contentRange;
}

/// HTTP transport abstraction supporting `Range` + `If-Range` (`206`/`200`/`412`/`416`).
abstract interface class RangeHttpClient {
  Future<RangeHttpResponse> fetchRange({
    required Uri url,
    required int resumeOffset,
    String? ifRangeEtag,
  });
}

/// Default `dart:io` HTTP client implementing RFC 9110 `Range` + `If-Range`.
class DartRangeHttpClient implements RangeHttpClient {
  DartRangeHttpClient({HttpClient? httpClient})
      : _httpClient = httpClient ?? HttpClient();

  final HttpClient _httpClient;

  @override
  Future<RangeHttpResponse> fetchRange({
    required Uri url,
    required int resumeOffset,
    String? ifRangeEtag,
  }) async {
    final req = await _httpClient.getUrl(url);
    if (resumeOffset > 0) {
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$resumeOffset-');
      if (ifRangeEtag != null && ifRangeEtag.trim().isNotEmpty) {
        req.headers.set(HttpHeaders.ifRangeHeader, ifRangeEtag.trim());
      }
    }
    final res = await req.close();
    final chunks = <int>[];
    await for (final chunk in res) {
      chunks.addAll(chunk);
    }
    return RangeHttpResponse(
      statusCode: res.statusCode,
      bodyBytes: chunks,
      etag: res.headers.value(HttpHeaders.etagHeader),
      contentRange: res.headers.value(HttpHeaders.contentRangeHeader),
    );
  }

  void close() => _httpClient.close();
}

/// Tantivy index lifecycle bridge for incremental indexing (`F-104`) and `Term(book_id)` deletion (`F-105`).
abstract interface class BookIndexBridge {
  Future<void> indexBook({
    required String bookId,
    required String editionId,
    required int version,
    required File bookDbFile,
  });

  Future<void> deleteBook(String bookId);
}

/// Optional callback to refresh verified artifact metadata after `412` or object replacement.
typedef MetadataRefresher = Future<BookDownloadSpec> Function(
  String bookId,
  String editionId,
);

/// Outcome of a download, resume, cancel, or delete operation.
class DownloadOperationOutcome {
  const DownloadOperationOutcome({
    required this.succeeded,
    required this.finalState,
    required this.userMessageUrdu,
    this.resumedFromOffset = 0,
    this.restartedFromZero = false,
    this.installedVersion,
    this.errorDetail,
  });

  final bool succeeded;
  final BookDownloadState finalState;
  final String userMessageUrdu;
  final int resumedFromOffset;
  final bool restartedFromZero;
  final int? installedVersion;
  final String? errorDetail;
}

/// Summary of startup crash reconciliation (`F-104` AC #4).
class StartupReconciliationReport {
  const StartupReconciliationReport({
    required this.reconciledToInstalled,
    required this.rolledBackCorrupt,
    required this.reindexedBooks,
    required this.cleanedTmpFiles,
  });

  final List<String> reconciledToInstalled;
  final List<String> rolledBackCorrupt;
  final List<String> reindexedBooks;
  final int cleanedTmpFiles;
}

/// Domain 2 Download Manager (`F-104` & `F-105`).
///
/// Implements:
/// - Pre-flight `RequiredFreeDiskBytes(S, K)` disk guard (`K=2` Mobile / `K=4` Desktop).
/// - Strict HTTP `If-Range` / `ETag` / `Content-Range` validation (`206`/`200`/`412`/`416`).
/// - Atomic DB + PDF artifact-set staging (`staging/{book_id}_v{ver}/` -> `books/{book_id}/v{ver}/`).
/// - Clean cancellation & rollback preserving any previously installed valid version.
/// - Post-rename crash reconciliation without deleting or redownloading valid books.
/// - Local book binary + Tantivy `Term(book_id)` deletion without touching `user_data_*.db`.
class BookDownloadManager {
  BookDownloadManager({
    required this.rootDir,
    required this.downloadsDb,
    required this.httpClient,
    required this.verifier,
    required this.indexBridge,
    this.concurrencyK = 2,
    this.osSafetyMarginBytes = 500 * 1024 * 1024,
    this.indexOverheadAlpha = 0.75,
    this.metadataRefresher,
  });

  static const String urduInsufficientDiskMessage =
      'اس آلے میں کافی جگہ دستیاب نہیں۔ کچھ جگہ خالی کر کے دوبارہ کوشش کریں۔';
  static const String urduOfflineDownloadMessage =
      'آپ ابھی آف لائن ہیں۔ کتاب ڈاؤن لوڈ کرنے کے لیے انٹرنیٹ درکار ہے۔';
  static const String urduDownloadErrorMessage =
      'کتاب ڈاؤن لوڈ نہیں ہو سکی۔ انٹرنیٹ چیک کر کے دوبارہ کوشش کریں۔';
  static const String urduDownloadSuccessMessage = 'کتاب کامیابی سے ڈاؤن لوڈ ہو گئی۔';
  static const String urduCancelledMessage = 'ڈاؤن لوڈ منسوخ کر دیا گیا۔';
  static const String urduRemovedMessage = 'کتاب کی فائل آلے سے ہٹا دی گئی۔';

  final Directory rootDir;
  final LocalDownloadsDatabase downloadsDb;
  final RangeHttpClient httpClient;
  final ArtifactVerifier verifier;
  final BookIndexBridge indexBridge;
  final int concurrencyK;
  final int osSafetyMarginBytes;
  final double indexOverheadAlpha;
  final MetadataRefresher? metadataRefresher;

  Directory get stagingRoot =>
      Directory('${rootDir.path}${Platform.pathSeparator}staging');
  Directory get booksRoot =>
      Directory('${rootDir.path}${Platform.pathSeparator}books');

  Directory stagingDirFor(String bookId, String editionId, int version) => Directory(
        '${stagingRoot.path}${Platform.pathSeparator}${bookId}_${editionId}_v$version',
      );

  Directory installedDirFor(String bookId, String editionId, int version) => Directory(
        '${booksRoot.path}${Platform.pathSeparator}$bookId${Platform.pathSeparator}$editionId${Platform.pathSeparator}v$version',
      );

  /// Pre-flight check for `RequiredFreeDiskBytes(S, K)` (`F-104` AC #1).
  int requiredFreeDiskBytesFor(List<BookDownloadSpec> batch) {
    final items = batch.expand((b) => b.toRestoreArtifactSizes()).toList();
    return computeRequiredFreeDiskBytes(
      items: items,
      concurrencyK: concurrencyK,
      indexOverheadAlpha: indexOverheadAlpha,
      osSafetyMarginBytes: osSafetyMarginBytes,
    );
  }

  /// Downloads (or resumes) a book's complete artifact set atomically (`F-104`).
  ///
  /// Set [simulateCrashAfterRename] to `true` only in crash-recovery tests to stop
  /// immediately after atomic directory rename and before `local_downloads.db` commits.
  Future<DownloadOperationOutcome> downloadBook({
    required BookDownloadSpec spec,
    required int availableFreeDiskBytes,
    bool isOnline = true,
    bool simulateCrashAfterRename = false,
  }) async {
    if (!isOnline) {
      final existingVer = downloadsDb.highestInstalledVersion(
        spec.bookId,
        editionId: spec.editionId,
      );
      return DownloadOperationOutcome(
        succeeded: false,
        finalState: existingVer != null
            ? BookDownloadState.installed
            : BookDownloadState.notInstalled,
        installedVersion: existingVer,
        userMessageUrdu: urduOfflineDownloadMessage,
      );
    }

    final requiredBytes = requiredFreeDiskBytesFor([spec]);
    if (availableFreeDiskBytes < requiredBytes) {
      final existingVer = downloadsDb.highestInstalledVersion(
        spec.bookId,
        editionId: spec.editionId,
      );
      return DownloadOperationOutcome(
        succeeded: false,
        finalState: existingVer != null
            ? BookDownloadState.installed
            : BookDownloadState.notInstalled,
        installedVersion: existingVer,
        userMessageUrdu: urduInsufficientDiskMessage,
        errorDetail: 'required=$requiredBytes available=$availableFreeDiskBytes',
      );
    }

    var activeSpec = spec;
    final stagingDir = stagingDirFor(activeSpec.bookId, activeSpec.editionId, activeSpec.version);
    await stagingDir.create(recursive: true);

    var observedResumeOffset = 0;
    var restartedFromZero = false;

    try {
      // 1. Download & verify DB artifact if required
      if (activeSpec.requiresDb) {
        final dbArt = activeSpec.dbArtifact;
        if (dbArt == null || dbArt.expectedZstSha256 == null) {
          throw InstallException('Missing required db_artifact metadata');
        }
        final dbResult = await _transferWithRangeSafety(
          spec: activeSpec,
          artifact: dbArt,
          stagingDir: stagingDir,
          partFileName: 'book.db.zst.part',
          onRefreshSpec: (refreshed) => activeSpec = refreshed,
        );
        observedResumeOffset = dbResult.resumedFromOffset;
        restartedFromZero = restartedFromZero || dbResult.restartedFromZero;

        final activeDbArt = activeSpec.dbArtifact!;
        final actualZstSha = await verifier.sha256File(dbResult.partFile);
        if (actualZstSha != activeDbArt.expectedZstSha256) {
          throw InstallException('book.db.zst sha256 mismatch');
        }

        final dbTmp = File('${stagingDir.path}${Platform.pathSeparator}book.db.tmp');
        await verifier.decompressZstd(dbResult.partFile, dbTmp);

        final actualDbSha = await verifier.sha256File(dbTmp);
        if (actualDbSha != activeDbArt.expectedSha256) {
          throw InstallException('book.db sha256 mismatch');
        }

        final quickOk = await verifier.pragmaQuickCheck(dbTmp);
        if (!quickOk) {
          throw InstallException('book.db PRAGMA quick_check failed');
        }

        final stagedDb = File('${stagingDir.path}${Platform.pathSeparator}book.db');
        await _replaceFile(dbTmp, stagedDb);
        if (await dbResult.partFile.exists()) {
          await dbResult.partFile.delete();
        }
      }

      // 2. Independently download & verify PDF artifact if required
      if (activeSpec.requiresPdf) {
        final pdfArt = activeSpec.pdfArtifact;
        if (pdfArt == null) {
          throw InstallException('Missing required pdf_artifact metadata');
        }
        final pdfResult = await _transferWithRangeSafety(
          spec: activeSpec,
          artifact: pdfArt,
          stagingDir: stagingDir,
          partFileName: 'book.pdf.part',
          onRefreshSpec: (refreshed) => activeSpec = refreshed,
        );
        if (observedResumeOffset == 0) {
          observedResumeOffset = pdfResult.resumedFromOffset;
        }
        restartedFromZero = restartedFromZero || pdfResult.restartedFromZero;

        final activePdfArt = activeSpec.pdfArtifact!;
        final pdfTmp = File('${stagingDir.path}${Platform.pathSeparator}book.pdf.tmp');
        await pdfResult.partFile.copy(pdfTmp.path);
        final actualPdfSha = await verifier.sha256File(pdfTmp);
        if (actualPdfSha != activePdfArt.expectedSha256) {
          throw InstallException('book.pdf sha256 mismatch');
        }

        final stagedPdf = File('${stagingDir.path}${Platform.pathSeparator}book.pdf');
        await _replaceFile(pdfTmp, stagedPdf);
        if (await pdfResult.partFile.exists()) {
          await pdfResult.partFile.delete();
        }
      }

      // 3. All-or-nothing atomic directory rename: staging/{book_id}_{edition_id}_v{ver}/ -> books/{book_id}/{edition_id}/v{ver}/
      final targetDir = installedDirFor(activeSpec.bookId, activeSpec.editionId, activeSpec.version);
      await targetDir.parent.create(recursive: true);
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }
      await stagingDir.rename(targetDir.path);

      if (simulateCrashAfterRename) {
        return DownloadOperationOutcome(
          succeeded: false,
          finalState: BookDownloadState.verifying,
          resumedFromOffset: observedResumeOffset,
          restartedFromZero: restartedFromZero,
          userMessageUrdu: urduDownloadErrorMessage,
          errorDetail: 'simulated crash post-rename pre-db-commit',
        );
      }

      // 4. Commit installed status in local_downloads.db
      downloadsDb.markVersionInstalled(
        bookId: activeSpec.bookId,
        editionId: activeSpec.editionId,
        bookVersion: activeSpec.version,
      );

      // 5. Incremental Tantivy indexing for Unicode books
      if (activeSpec.isUnicodeIndexable) {
        final installedDb = File('${targetDir.path}${Platform.pathSeparator}book.db');
        await indexBridge.indexBook(
          bookId: activeSpec.bookId,
          editionId: activeSpec.editionId,
          version: activeSpec.version,
          bookDbFile: installedDb,
        );
        downloadsDb.markIndexed(
          bookId: activeSpec.bookId,
          editionId: activeSpec.editionId,
          bookVersion: activeSpec.version,
        );
      }

      return DownloadOperationOutcome(
        succeeded: true,
        finalState: BookDownloadState.installed,
        resumedFromOffset: observedResumeOffset,
        restartedFromZero: restartedFromZero,
        installedVersion: activeSpec.version,
        userMessageUrdu: urduDownloadSuccessMessage,
      );
    } catch (e) {
      await _cleanupDir(stagingDir);
      downloadsDb.deleteStagingForVersion(
        bookId: activeSpec.bookId,
        editionId: activeSpec.editionId,
        bookVersion: activeSpec.version,
      );
      final existingVer = downloadsDb.highestInstalledVersion(
        activeSpec.bookId,
        editionId: activeSpec.editionId,
      );
      return DownloadOperationOutcome(
        succeeded: false,
        finalState: existingVer != null
            ? BookDownloadState.installed
            : BookDownloadState.notInstalled,
        resumedFromOffset: observedResumeOffset,
        restartedFromZero: restartedFromZero,
        installedVersion: existingVer,
        userMessageUrdu: urduDownloadErrorMessage,
        errorDetail: e.toString(),
      );
    }
  }

  /// Safely cancels an in-progress or paused download/update (`F-104` AC #3).
  ///
  /// Deletes `staging/{book_id}_v{ver}/` and resets staging rows.
  /// If a valid previously installed version (`v{old}`) exists, preserves it and
  /// returns [BookDownloadState.installed]; otherwise returns [BookDownloadState.notInstalled].
  Future<DownloadOperationOutcome> cancelDownload({
    required String bookId,
    required String editionId,
    required int version,
  }) async {
    final stagingDir = stagingDirFor(bookId, editionId, version);
    await _cleanupDir(stagingDir);
    downloadsDb.deleteStagingForVersion(
      bookId: bookId,
      editionId: editionId,
      bookVersion: version,
    );

    final existingVer = downloadsDb.highestInstalledVersion(
      bookId,
      editionId: editionId,
    );
    return DownloadOperationOutcome(
      succeeded: true,
      finalState: existingVer != null
          ? BookDownloadState.installed
          : BookDownloadState.notInstalled,
      installedVersion: existingVer,
      userMessageUrdu: urduCancelledMessage,
    );
  }

  /// Removes a locally installed book binary & Tantivy segment (`F-105`).
  ///
  /// Never touches `user_data_*.db` annotations (bookmarks, notes, highlights).
  Future<DownloadOperationOutcome> removeInstalledBook({
    required String bookId,
    required String editionId,
  }) async {
    final editionDir = Directory(
      '${booksRoot.path}${Platform.pathSeparator}$bookId${Platform.pathSeparator}$editionId',
    );
    if (await editionDir.exists()) {
      await editionDir.delete(recursive: true);
    }
    await indexBridge.deleteBook(bookId);
    downloadsDb.deleteAllForBook(bookId, editionId: editionId);

    return const DownloadOperationOutcome(
      succeeded: true,
      finalState: BookDownloadState.notInstalled,
      userMessageUrdu: urduRemovedMessage,
    );
  }

  /// Startup crash reconciliation (`F-104` AC #4).
  ///
  /// Detects versions whose `staging/{book_id}_v{ver}/` directory was atomically
  /// renamed to `books/{book_id}/v{ver}/` before `local_downloads.db` committed
  /// `installed`. Validates required files and promotes valid sets to `installed`
  /// (scheduling Tantivy indexing if needed) without deleting or redownloading.
  Future<StartupReconciliationReport> reconcileOnStartup() async {
    final reconciled = <String>[];
    final rolledBack = <String>[];
    final reindexed = <String>[];
    var cleanedTmp = 0;

    // 1. Clean orphaned .tmp files in staging/
    if (await stagingRoot.exists()) {
      await for (final entity in stagingRoot.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.tmp')) {
          await entity.delete();
          cleanedTmp++;
        }
      }
    }

    // 2. Reconcile any non-installed rows whose committed directory exists on disk
    final allRows = downloadsDb.listAll();
    final grouped = <String, List<LocalDownloadRow>>{};
    for (final row in allRows) {
      if (row.status == 'staging' || row.status == 'verified') {
        final key = '${row.bookId}::${row.editionId}::${row.bookVersion}';
        grouped.putIfAbsent(key, () => []).add(row);
      }
    }

    for (final entry in grouped.entries) {
      final rows = entry.value;
      final sample = rows.first;
      final committedDir = installedDirFor(sample.bookId, sample.editionId, sample.bookVersion);
      if (!await committedDir.exists()) {
        continue;
      }

      var allValid = true;
      File? dbFile;
      for (final row in rows) {
        final fileName = row.format == 'unicode' ? 'book.db' : 'book.pdf';
        final f = File('${committedDir.path}${Platform.pathSeparator}$fileName');
        if (!await f.exists()) {
          allValid = false;
          break;
        }
        final actualSha = await verifier.sha256File(f);
        if (actualSha != row.sha256) {
          allValid = false;
          break;
        }
        if (row.format == 'unicode') {
          final ok = await verifier.pragmaQuickCheck(f);
          if (!ok) {
            allValid = false;
            break;
          }
          dbFile = f;
        }
      }

      if (allValid) {
        downloadsDb.markVersionInstalled(
          bookId: sample.bookId,
          editionId: sample.editionId,
          bookVersion: sample.bookVersion,
        );
        reconciled.add(entry.key);

        final hasPendingIndex = rows.any(
          (r) => r.format == 'unicode' && r.indexState == 'pending',
        );
        if (hasPendingIndex && dbFile != null) {
          await indexBridge.indexBook(
            bookId: sample.bookId,
            editionId: sample.editionId,
            version: sample.bookVersion,
            bookDbFile: dbFile,
          );
          downloadsDb.markIndexed(
            bookId: sample.bookId,
            editionId: sample.editionId,
            bookVersion: sample.bookVersion,
          );
          reindexed.add(entry.key);
        }
      } else {
        await _cleanupDir(committedDir);
        downloadsDb.deleteStagingForVersion(
          bookId: sample.bookId,
          editionId: sample.editionId,
          bookVersion: sample.bookVersion,
        );
        rolledBack.add(entry.key);
      }
    }

    return StartupReconciliationReport(
      reconciledToInstalled: reconciled,
      rolledBackCorrupt: rolledBack,
      reindexedBooks: reindexed,
      cleanedTmpFiles: cleanedTmp,
    );
  }

  Future<_TransferResult> _transferWithRangeSafety({
    required BookDownloadSpec spec,
    required DownloadArtifactSpec artifact,
    required Directory stagingDir,
    required String partFileName,
    required void Function(BookDownloadSpec refreshed) onRefreshSpec,
  }) async {
    final partFile = File('${stagingDir.path}${Platform.pathSeparator}$partFileName');
    final existingRow = downloadsDb.getDownload(
      bookId: spec.bookId,
      editionId: spec.editionId,
      format: artifact.format,
      bookVersion: spec.version,
    );

    final now = DateTime.now().toUtc().toIso8601String();
    var resumeOffset = await partFile.exists() ? await partFile.length() : 0;
    var expectedEtag = existingRow?.etag;
    var restartedFromZero = false;

    downloadsDb.upsertDownload(
      LocalDownloadRow(
        bookId: spec.bookId,
        editionId: spec.editionId,
        format: artifact.format,
        bookVersion: spec.version,
        relativePath: 'books/${spec.bookId}/${spec.editionId}/v${spec.version}/${partFileName.replaceAll('.part', '')}',
        compressedSizeBytes: artifact.compressedBytes,
        installedSizeBytes: artifact.uncompressedBytes,
        sha256: artifact.expectedSha256,
        etag: expectedEtag,
        indexState: artifact.format == 'unicode' && spec.isUnicodeIndexable
            ? 'pending'
            : 'not_applicable',
        status: 'staging',
        installedAt: now,
        lastVerifiedAt: now,
      ),
    );

    var response = await httpClient.fetchRange(
      url: artifact.url,
      resumeOffset: resumeOffset,
      ifRangeEtag: resumeOffset > 0 ? expectedEtag : null,
    );

    if (resumeOffset > 0) {
      if (response.statusCode == HttpStatus.partialContent) {
        final etagMatches = expectedEtag == null ||
            expectedEtag.isEmpty ||
            response.etag == expectedEtag;
        final rangeOk = _isValidContentRange(
          response.contentRange,
          resumeOffset,
        );
        if (!etagMatches || !rangeOk) {
          // Stale or mismatched object on 206: discard .part and restart from byte 0.
          if (await partFile.exists()) await partFile.delete();
          restartedFromZero = true;
          resumeOffset = 0;
          if (metadataRefresher != null) {
            final refreshed = await metadataRefresher!(spec.bookId, spec.editionId);
            onRefreshSpec(refreshed);
          }
          response = await httpClient.fetchRange(
            url: artifact.url,
            resumeOffset: 0,
          );
        } else {
          await partFile.writeAsBytes(response.bodyBytes, mode: FileMode.append);
          downloadsDb.updateEtag(
            bookId: spec.bookId,
            editionId: spec.editionId,
            format: artifact.format,
            bookVersion: spec.version,
            etag: response.etag ?? expectedEtag,
          );
          return _TransferResult(
            partFile: partFile,
            resumedFromOffset: resumeOffset,
            restartedFromZero: false,
          );
        }
      } else if (response.statusCode == HttpStatus.ok ||
          response.statusCode == HttpStatus.preconditionFailed ||
          response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        // Replacement or precondition failure: discard stale .part and restart from byte 0.
        if (await partFile.exists()) await partFile.delete();
        restartedFromZero = true;
        resumeOffset = 0;
        if (response.statusCode == HttpStatus.preconditionFailed ||
            response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
          if (metadataRefresher != null) {
            final refreshed = await metadataRefresher!(spec.bookId, spec.editionId);
            onRefreshSpec(refreshed);
          }
          response = await httpClient.fetchRange(
            url: artifact.url,
            resumeOffset: 0,
          );
        }
      }
    }

    if (response.statusCode != HttpStatus.ok) {
      throw InstallException('HTTP ${response.statusCode}');
    }

    await partFile.writeAsBytes(response.bodyBytes, mode: FileMode.writeOnly);
    downloadsDb.updateEtag(
      bookId: spec.bookId,
      editionId: spec.editionId,
      format: artifact.format,
      bookVersion: spec.version,
      etag: response.etag ?? expectedEtag,
    );

    return _TransferResult(
      partFile: partFile,
      resumedFromOffset: resumeOffset,
      restartedFromZero: restartedFromZero,
    );
  }

  bool _isValidContentRange(String? header, int expectedStart) {
    if (header == null || header.trim().isEmpty) return false;
    final match = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+|\*)').firstMatch(header);
    if (match == null) return false;
    final start = int.tryParse(match.group(1)!);
    return start == expectedStart;
  }

  Future<void> _replaceFile(File source, File target) async {
    if (Platform.isWindows && await target.exists()) {
      final backup = File('${target.path}.prev');
      if (await backup.exists()) {
        await backup.delete();
      }
      await target.rename(backup.path);
      try {
        await source.rename(target.path);
        if (await backup.exists()) {
          await backup.delete();
        }
      } catch (_) {
        if (await backup.exists() && !await target.exists()) {
          await backup.rename(target.path);
        }
        rethrow;
      }
      return;
    }
    await source.rename(target.path);
  }

  Future<void> _cleanupDir(Directory dir) async {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

class _TransferResult {
  const _TransferResult({
    required this.partFile,
    required this.resumedFromOffset,
    required this.restartedFromZero,
  });

  final File partFile;
  final int resumedFromOffset;
  final bool restartedFromZero;
}
