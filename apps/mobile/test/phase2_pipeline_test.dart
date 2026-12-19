import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/downloads/resumable_installer.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_journal.dart';

class _FakeDownloader implements ChunkedDownloader {
  _FakeDownloader(this.bytes);
  final List<int> bytes;
  int? observedResumeOffset;

  @override
  Future<void> downloadRange({
    required Uri url,
    required File partFile,
    required int resumeOffset,
  }) async {
    observedResumeOffset = resumeOffset;
    await partFile.writeAsBytes(bytes, mode: FileMode.writeOnly);
  }
}

class _FakeVerifier implements ArtifactVerifier {
  _FakeVerifier({this.quickCheckOk = true});
  final bool quickCheckOk;

  @override
  Future<void> decompressZstd(File zstFile, File outTmpFile) async {
    await outTmpFile.writeAsBytes(await zstFile.readAsBytes());
  }

  @override
  Future<bool> pragmaQuickCheck(File sqliteFile) async => quickCheckOk;

  @override
  Future<String> sha256File(File file) async => 'hash-${await file.length()}';
}

void main() {
  test('T-009 computeRequiredFreeDiskBytes accounts for concurrency K and margin', () {
    final requiredBytes = computeRequiredFreeDiskBytes(
      items: const [
        RestoreArtifactSize(compressedBytes: 100, uncompressedBytes: 400, isUnicode: true),
        RestoreArtifactSize(compressedBytes: 200, uncompressedBytes: 800, isUnicode: false),
      ],
      concurrencyK: 1,
      osSafetyMarginBytes: 1000,
    );
    // totalUncompressed=1200 + peakStaging(k=1)=1000 + indexHeadroom(0.75*400)=300 + margin=1000
    expect(requiredBytes, 3500);
  });

  test('T-009 AtomicBookInstaller resumes, verifies dual SHA-256, and cleans .part', () async {
    final tmpDir = await Directory.systemTemp.createTemp('mk_t009_');
    addTearDown(() => tmpDir.delete(recursive: true));

    final staging = Directory('${tmpDir.path}/staging');
    final target = File('${tmpDir.path}/books/b1/v1/book.db');
    final payload = [1, 2, 3, 4, 5];

    final dl = _FakeDownloader(payload);
    final installer = AtomicBookInstaller(
      downloader: dl,
      verifier: _FakeVerifier(),
    );

    final installed = await installer.installBook(
      url: Uri.parse('https://cdn.maktabatulkabeer.example.org/books/b1/v1/book.db.zst'),
      stagingDir: staging,
      targetDbFile: target,
      expectedZstSha256: 'hash-5',
      expectedDbSha256: 'hash-5',
    );

    expect(await installed.exists(), isTrue);
    expect(dl.observedResumeOffset, 0);
    expect(staging.listSync(), isEmpty);
  });

  test('T-009 AtomicBookInstaller rejects corrupt SQLite quick_check', () async {
    final tmpDir = await Directory.systemTemp.createTemp('mk_t009_bad_');
    addTearDown(() => tmpDir.delete(recursive: true));

    final installer = AtomicBookInstaller(
      downloader: _FakeDownloader([1, 2, 3]),
      verifier: _FakeVerifier(quickCheckOk: false),
    );

    await expectLater(
      () => installer.installBook(
        url: Uri.parse('https://cdn.maktabatulkabeer.example.org/books/b1/v1/book.db.zst'),
        stagingDir: Directory('${tmpDir.path}/staging'),
        targetDbFile: File('${tmpDir.path}/books/b1/v1/book.db'),
        expectedZstSha256: 'hash-3',
        expectedDbSha256: 'hash-3',
      ),
      throwsA(isA<InstallException>()),
    );
  });

  test('T-010 GuestMigrationPlanner remaps colliding parent/child FKs and gates cleanup', () {
    var seq = 0;
    final planner = GuestMigrationPlanner(nextUuid: () => 'new-${++seq}');

    final entries = planner.stageMigration(
      migrationId: 'mig-1',
      targetUserId: 'user-1',
      existingTargetIds: {'ws-1', 'note-1'},
      guestRecords: const [
        GuestEntityRecord(entityType: 'research_workspaces', id: 'ws-1'),
        GuestEntityRecord(entityType: 'notes', id: 'note-1'),
        GuestEntityRecord(
          entityType: 'workspace_items',
          id: 'item-1',
          parentWorkspaceId: 'ws-1',
          refEntityId: 'note-1',
          refItemType: 'notes',
        ),
      ],
    );

    final wsEntry = entries.firstWhere((e) => e.sourceEntityId == 'ws-1');
    final noteEntry = entries.firstWhere((e) => e.sourceEntityId == 'note-1');
    final itemEntry = entries.firstWhere((e) => e.sourceEntityId == 'item-1');

    expect(wsEntry.targetEntityId, isNot('ws-1'));
    expect(noteEntry.targetEntityId, isNot('note-1'));
    expect(itemEntry.remappedParentWorkspaceId, wsEntry.targetEntityId);
    expect(itemEntry.remappedRefEntityId, noteEntry.targetEntityId);
    expect(planner.canFinalizeCleanup(entries), isFalse);

    for (var i = 0; i < entries.length; i++) {
      entries[i].status = MigrationRowStatus.acked;
      entries[i].serverRevision = i + 1;
    }
    expect(planner.canFinalizeCleanup(entries), isTrue);
  });
}
