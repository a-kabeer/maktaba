import 'dart:io';

import 'package:maktabatul_kabeer/core/downloads/resumable_installer.dart';

/// State machine for signed catalog manifest refresh (`docs/08` Domain 1.4, `F-102`).
enum CatalogRefreshState {
  cachedReady,
  manifestFetching,
  verifyingSignature,
  swappingCatalog,
  rejectedKeepPrevious,
}

/// Detached RFC 8785 + Ed25519 signature envelope returned by `GET /api/v1/catalog/manifest`.
class ManifestSignatureEnvelope {
  const ManifestSignatureEnvelope({
    required this.keyId,
    required this.algorithm,
    required this.manifestVersion,
    required this.publishedAtUnix,
    required this.expiresAtUnix,
    required this.payloadSha256,
    required this.signatureB64,
  });

  final String keyId;
  final String algorithm;
  final int manifestVersion;
  final int publishedAtUnix;
  final int expiresAtUnix;
  final String payloadSha256;
  final String signatureB64;
}

/// Signed catalog manifest payload.
class SignedCatalogManifest {
  const SignedCatalogManifest({
    required this.canonicalPayloadBytes,
    required this.envelope,
    required this.catalogDbUrl,
    required this.expectedZstSha256,
    required this.expectedDbSha256,
  });

  final List<int> canonicalPayloadBytes;
  final ManifestSignatureEnvelope envelope;
  final Uri catalogDbUrl;
  final String expectedZstSha256;
  final String expectedDbSha256;
}

/// Verification failure reasons (`F-102`).
enum ManifestVerificationFailure {
  revokedKey,
  unknownKey,
  unsupportedAlgorithm,
  expired,
  rollbackRejected,
  payloadDigestMismatch,
  invalidSignature,
}

class ManifestVerificationResult {
  const ManifestVerificationResult.valid() : failure = null;
  const ManifestVerificationResult.invalid(this.failure);

  final ManifestVerificationFailure? failure;
  bool get isValid => failure == null;
}

/// Verifies RFC 8785 JCS + Ed25519 signature, trust bundle, revocation list, expiry & anti-rollback.
abstract interface class ManifestSignatureVerifier {
  Future<ManifestVerificationResult> verify({
    required SignedCatalogManifest manifest,
    required int nowUnix,
    required int highestVerifiedVersion,
  });
}

/// Fetches `GET /api/v1/catalog/manifest`.
abstract interface class CatalogManifestFetcher {
  Future<SignedCatalogManifest> fetchLatestManifest();
}

/// Outcome of a signed catalog refresh attempt.
class CatalogRefreshOutcome {
  const CatalogRefreshOutcome({
    required this.succeeded,
    required this.finalState,
    required this.highestVerifiedVersion,
    required this.userMessageUrdu,
    this.verificationFailure,
    this.errorDetail,
  });

  final bool succeeded;
  final CatalogRefreshState finalState;
  final int highestVerifiedVersion;
  final String userMessageUrdu;
  final ManifestVerificationFailure? verificationFailure;
  final String? errorDetail;
}

/// Signed catalog manifest refresh & atomic `catalog.db` swap service (`F-102`).
///
/// Guarantees:
/// - Rejects rolled-back `manifest_version`, expired manifests, revoked/unknown `kid`,
///   or tampered signatures without touching existing `catalog.db`.
/// - Verifies dual SHA-256 (`zst_sha256` and `db_sha256`) and `PRAGMA quick_check == ok`
///   before atomically replacing `catalog.db`.
/// - Always emits plain, zero-jargon Urdu user messages.
class SignedCatalogRefreshService {
  SignedCatalogRefreshService({
    required this.fetcher,
    required this.signatureVerifier,
    required this.downloader,
    required this.artifactVerifier,
    int Function()? clockUnixSeconds,
  }) : _clockUnixSeconds =
           clockUnixSeconds ??
           (() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000);

  static const String urduRefreshErrorMessage =
      'فہرست تازہ نہیں ہو سکی۔ موجودہ فہرست محفوظ ہے۔';
  static const String urduRefreshSuccessMessage = 'فہرست تازہ ہو گئی۔';

  final CatalogManifestFetcher fetcher;
  final ManifestSignatureVerifier signatureVerifier;
  final ChunkedDownloader downloader;
  final ArtifactVerifier artifactVerifier;
  final int Function() _clockUnixSeconds;

  final List<CatalogRefreshState> transitionLog = [];

  Future<CatalogRefreshOutcome> refreshCatalog({
    required Directory stagingDir,
    required File targetCatalogDb,
    required int highestVerifiedVersion,
  }) async {
    transitionLog.clear();
    _record(CatalogRefreshState.manifestFetching);

    final SignedCatalogManifest manifest;
    try {
      manifest = await fetcher.fetchLatestManifest();
    } catch (e) {
      _record(CatalogRefreshState.rejectedKeepPrevious);
      _record(CatalogRefreshState.cachedReady);
      return CatalogRefreshOutcome(
        succeeded: false,
        finalState: CatalogRefreshState.cachedReady,
        highestVerifiedVersion: highestVerifiedVersion,
        userMessageUrdu: urduRefreshErrorMessage,
        errorDetail: e.toString(),
      );
    }

    _record(CatalogRefreshState.verifyingSignature);
    final nowUnix = _clockUnixSeconds();

    if (manifest.envelope.algorithm != 'Ed25519') {
      return _reject(
        highestVerifiedVersion,
        ManifestVerificationFailure.unsupportedAlgorithm,
      );
    }
    // expires_at is exclusive: equality is already expired.
    if (nowUnix >= manifest.envelope.expiresAtUnix) {
      return _reject(
        highestVerifiedVersion,
        ManifestVerificationFailure.expired,
      );
    }
    if (manifest.envelope.manifestVersion <= highestVerifiedVersion) {
      return _reject(
        highestVerifiedVersion,
        ManifestVerificationFailure.rollbackRejected,
      );
    }

    final ManifestVerificationResult verification;
    try {
      verification = await signatureVerifier.verify(
        manifest: manifest,
        nowUnix: nowUnix,
        highestVerifiedVersion: highestVerifiedVersion,
      );
    } catch (e) {
      return _reject(
        highestVerifiedVersion,
        ManifestVerificationFailure.invalidSignature,
        errorDetail: e.toString(),
      );
    }
    if (!verification.isValid) {
      return _reject(
        highestVerifiedVersion,
        verification.failure ?? ManifestVerificationFailure.invalidSignature,
      );
    }

    _record(CatalogRefreshState.swappingCatalog);
    final versionStaging = Directory(
      '${stagingDir.path}${Platform.pathSeparator}catalog_v${manifest.envelope.manifestVersion}',
    );
    await versionStaging.create(recursive: true);
    await targetCatalogDb.parent.create(recursive: true);

    final partFile = File(
      '${versionStaging.path}${Platform.pathSeparator}catalog.db.zst.part',
    );
    final tmpFile = File(
      '${versionStaging.path}${Platform.pathSeparator}catalog.db.tmp',
    );

    try {
      final resumeOffset = await partFile.exists()
          ? await partFile.length()
          : 0;
      await downloader.downloadRange(
        url: manifest.catalogDbUrl,
        partFile: partFile,
        resumeOffset: resumeOffset,
      );

      final actualZstHash = await artifactVerifier.sha256File(partFile);
      if (actualZstHash != manifest.expectedZstSha256) {
        throw InstallException('catalog zst_sha256 mismatch');
      }

      await artifactVerifier.decompressZstd(partFile, tmpFile);
      final actualDbHash = await artifactVerifier.sha256File(tmpFile);
      if (actualDbHash != manifest.expectedDbSha256) {
        throw InstallException('catalog db_sha256 mismatch');
      }

      final quickCheckOk = await artifactVerifier.pragmaQuickCheck(tmpFile);
      if (!quickCheckOk) {
        throw InstallException('catalog PRAGMA quick_check failed');
      }

      await _atomicReplaceFile(tmpFile, targetCatalogDb);
      await _cleanupDir(versionStaging);

      _record(CatalogRefreshState.cachedReady);
      return CatalogRefreshOutcome(
        succeeded: true,
        finalState: CatalogRefreshState.cachedReady,
        highestVerifiedVersion: manifest.envelope.manifestVersion,
        userMessageUrdu: urduRefreshSuccessMessage,
      );
    } catch (e) {
      await _cleanupDir(versionStaging);
      _record(CatalogRefreshState.rejectedKeepPrevious);
      _record(CatalogRefreshState.cachedReady);
      return CatalogRefreshOutcome(
        succeeded: false,
        finalState: CatalogRefreshState.cachedReady,
        highestVerifiedVersion: highestVerifiedVersion,
        userMessageUrdu: urduRefreshErrorMessage,
        errorDetail: e.toString(),
      );
    }
  }

  CatalogRefreshOutcome _reject(
    int highestVerifiedVersion,
    ManifestVerificationFailure failure, {
    String? errorDetail,
  }) {
    _record(CatalogRefreshState.rejectedKeepPrevious);
    _record(CatalogRefreshState.cachedReady);
    return CatalogRefreshOutcome(
      succeeded: false,
      finalState: CatalogRefreshState.cachedReady,
      highestVerifiedVersion: highestVerifiedVersion,
      userMessageUrdu: urduRefreshErrorMessage,
      verificationFailure: failure,
      errorDetail: errorDetail,
    );
  }

  void _record(CatalogRefreshState state) {
    transitionLog.add(state);
  }

  Future<void> _atomicReplaceFile(File source, File target) async {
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
