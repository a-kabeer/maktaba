import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';

void main() {
  test('F-111 persists and restores the most recent autosaved session', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    db.upsertReadingSession(
      const ReadingSessionRow(
        id: 'session-manual',
        name: 'فقہ کا مطالعہ',
        tabsJson:
            '[{"book_id":"book-a","edition_id":"edition-a","volume":1,"page":14}]',
        activeTabIndex: 0,
        isAutosave: false,
        updatedAt: '2026-12-22T10:00:00Z',
      ),
    );
    db.upsertReadingSession(
      const ReadingSessionRow(
        id: 'session-autosave-old',
        name: 'خودکار محفوظ نشست',
        tabsJson:
            '[{"book_id":"book-a","edition_id":"edition-a","volume":1,"page":14}]',
        activeTabIndex: 0,
        isAutosave: true,
        updatedAt: '2026-12-22T10:01:00Z',
      ),
    );
    db.upsertReadingSession(
      const ReadingSessionRow(
        id: 'session-autosave-new',
        name: 'خودکار محفوظ نشست',
        tabsJson:
            '[{"book_id":"book-a","edition_id":"edition-a","volume":1,"page":14},{"book_id":"book-b","edition_id":"edition-b","volume":2,"page":9}]',
        activeTabIndex: 1,
        isAutosave: true,
        updatedAt: '2026-12-22T10:05:00Z',
      ),
    );

    final restored = db.getAutosaveReadingSession();
    expect(restored?.id, 'session-autosave-new');
    expect(restored?.activeTabIndex, 1);
    expect(restored?.tabsJson, contains('book-b'));
    expect(db.listReadingSessions(), hasLength(3));

    db.removeReadingSession('session-autosave-new');
    expect(db.getAutosaveReadingSession()?.id, 'session-autosave-old');
    expect(db.listReadingSessions(includeDeleted: true), hasLength(3));
  });

  test('F-111 rejects invalid session JSON and active tab coordinates', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    expect(
      () => db.upsertReadingSession(
        const ReadingSessionRow(
          id: 'invalid-json',
          name: 'Invalid',
          tabsJson: '{not-json}',
          activeTabIndex: 0,
          isAutosave: true,
          updatedAt: '2026-12-22T10:00:00Z',
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => db.upsertReadingSession(
        const ReadingSessionRow(
          id: 'invalid-index',
          name: 'Invalid',
          tabsJson: '[{"book_id":"book-a"}]',
          activeTabIndex: 1,
          isAutosave: true,
          updatedAt: '2026-12-22T10:00:00Z',
        ),
      ),
      throwsArgumentError,
    );
    expect(
      () => db.upsertReadingSession(
        const ReadingSessionRow(
          id: 'missing-edition',
          name: 'Invalid',
          tabsJson: '[{"book_id":"book-a"}]',
          activeTabIndex: 0,
          isAutosave: true,
          updatedAt: '2026-12-22T10:00:00Z',
        ),
      ),
      throwsArgumentError,
    );
    expect(
      () => db.upsertReadingSession(
        const ReadingSessionRow(
          id: 'invalid-scroll-ratio',
          name: 'Invalid',
          tabsJson: '[{"book_id":"book-a","edition_id":"edition-a","scroll_ratio":1.2}]',
          activeTabIndex: 0,
          isAutosave: true,
          updatedAt: '2026-12-22T10:00:00Z',
        ),
      ),
      throwsArgumentError,
    );
  });
}
