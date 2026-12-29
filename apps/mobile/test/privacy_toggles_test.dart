import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';

void main() {
  test(
    'F-118 pause and resume privacy transitions are idempotent and preserve local rows',
    () {
      final db = LocalUserDatabase.inMemory();
      addTearDown(db.close);

      db.addBookmark(
        const BookmarkRow(
          id: 'bm-1',
          bookId: 'sample-ur-001',
          volume: 1,
          page: 1,
          label: 'Local bookmark',
          syncState: 'local_only',
        ),
      );
      db.addBookmark(
        const BookmarkRow(
          id: 'bm-synced',
          bookId: 'sample-ur-001',
          volume: 1,
          page: 2,
          label: 'Synced bookmark',
          syncState: 'synced',
        ),
      );
      db.upsertNote(
        const NoteRow(
          id: 'n-1',
          bookId: 'sample-ur-001',
          editionId: 'ed-1',
          bodyMarkdown: 'Test note',
          updatedAt: '2026-12-29T12:00:00Z',
          syncState: 'pending',
        ),
      );

      // Pause twice -> idempotent; synced row untouched; no data lost.
      expect(db.pauseAnnotationsForPrivacy(), 2);
      expect(db.pauseAnnotationsForPrivacy(), 0);

      final pausedBms = db.listBookmarks();
      expect(pausedBms.length, 2);
      expect(
        pausedBms.firstWhere((b) => b.id == 'bm-1').syncState,
        'paused_by_privacy',
      );
      expect(
        pausedBms.firstWhere((b) => b.id == 'bm-synced').syncState,
        'synced',
      );
      expect(db.listNotes().single.syncState, 'paused_by_privacy');

      // Resume twice -> idempotent; rows become pending without duplication.
      expect(db.resumePausedPrivacyRows(), 2);
      expect(db.resumePausedPrivacyRows(), 0);
      expect(db.listBookmarks().length, 2);
      expect(
        db.listBookmarks().firstWhere((b) => b.id == 'bm-1').syncState,
        'pending',
      );
      expect(db.listNotes().single.syncState, 'pending');
    },
  );
}
