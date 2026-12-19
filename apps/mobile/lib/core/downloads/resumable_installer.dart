import 'dart:io';

/// Candidate artifact for concurrency-aware disk pre-flight calculation (P0-7).
class RestoreArtifactSize {
  const RestoreArtifactSize({
    required this.compressedBytes,
    required this.uncompressedBytes,
    required this.isUnicode,
  });

  final int compressedBytes;
  final int uncompressedBytes;
  final bool isUnicode;
}

/// Computes `RequiredFreeDiskBytes(S, K)` per ADR-001 Rev 1.3 Section 5.2.
int computeRequiredFreeDiskBytes({
  required List<RestoreArtifactSize> items,
  required int concurrencyK,
  double indexOverheadAlpha = 0.75,
  int osSafetyMarginBytes = 500 * 1024 * 1024,
}) {
  if (items.isEmpty) return osSafetyMarginBytes;

  final totalUncompressed = items.fold<int>(
    0,
    (sum, item) => sum + item.uncompressedBytes,
  );

  final sortedStagingCosts = items
      .map((i) => i.compressedBytes + i.uncompressedBytes)
      .toList()
    ..sort((a, b) => b.compareTo(a));

  final k = concurrencyK.clamp(1, sortedStagingCosts.length);
  final peakStaging = sortedStagingCosts
      .take(k)
      .fold<int>(0, (sum, cost) => sum + cost);

  final unicodeUncompressed = items
      .where((i) => i.isUnicode)
      .fold<int>(0, (sum, i) => sum + i.uncompressedBytes);
  final indexHeadroom = (unicodeUncompressed * indexOverheadAlpha).ceil();

  return totalUncompressed + peakStaging + indexHeadroom + osSafetyMarginBytes;
}

abstract interface class ChunkedDownloader {
  /// Downloads remaining bytes starting at [resumeOffset] into [partFile].
  Future<void> downloadRange({
    required Uri url,
    required File partFile,
    required int resumeOffset,
  });
}

abstract interface class ArtifactVerifier {
  Future<String> sha256File(File file);
  Future<void> decompressZstd(File zstFile, File outTmpFile);
  Future<bool> pragmaQuickCheck(File sqliteFile);
}

class InstallException implements Exception {
  InstallException(this.message);
  final String message;

  @override
  String toString() => 'InstallException: $message';
}

/// Atomic client installer (`T-009`):
/// .part (Range resume) -> verify zst_sha256 -> decompress .tmp -> verify db_sha256
/// -> PRAGMA quick_check -> atomic rename -> delete .part.
class AtomicBookInstaller {
  AtomicBookInstaller({
    required this.downloader,
    required this.verifier,
  });

  final ChunkedDownloader downloader;
  final ArtifactVerifier verifier;

  Future<File> installBook({
    required Uri url,
    required Directory stagingDir,
    required File targetDbFile,
    required String expectedZstSha256,
    required String expectedDbSha256,
  }) async {
    await stagingDir.create(recursive: true);
    await targetDbFile.parent.create(recursive: true);

    final baseName = targetDbFile.uri.pathSegments.last;
    final partFile = File('${stagingDir.path}${Platform.pathSeparator}$baseName.zst.part');
    final tmpFile = File('${stagingDir.path}${Platform.pathSeparator}$baseName.tmp');

    final resumeOffset = await partFile.exists() ? await partFile.length() : 0;
    await downloader.downloadRange(
      url: url,
      partFile: partFile,
      resumeOffset: resumeOffset,
    );

    final actualZstHash = await verifier.sha256File(partFile);
    if (actualZstHash != expectedZstSha256) {
      throw InstallException('zst_sha256 mismatch');
    }

    await verifier.decompressZstd(partFile, tmpFile);
    final actualDbHash = await verifier.sha256File(tmpFile);
    if (actualDbHash != expectedDbSha256) {
      if (await tmpFile.exists()) await tmpFile.delete();
      throw InstallException('db_sha256 mismatch');
    }

    final ok = await verifier.pragmaQuickCheck(tmpFile);
    if (!ok) {
      if (await tmpFile.exists()) await tmpFile.delete();
      throw InstallException('PRAGMA quick_check failed');
    }

    final installed = await tmpFile.rename(targetDbFile.path);
    if (await partFile.exists()) {
      await partFile.delete();
    }
    return installed;
  }
}
