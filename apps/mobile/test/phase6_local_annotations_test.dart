import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';

void main() {
  test('F-110 stores notes and preserves deleted rows as local tombstones', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    db.upsertNote(
      const NoteRow(
        id: 'note-1',
        bookId: 'book-1',
        editionId: 'edition-1',
        passageId: 'passage-4',
        bodyMarkdown: 'اہم عبارت',
        updatedAt: '2026-12-22T10:00:00Z',
      ),
    );

    expect(db.listNotes(bookId: 'book-1').single.bodyMarkdown, 'اہم عبارت');
    db.removeNote('note-1');
    expect(db.listNotes(bookId: 'book-1'), isEmpty);
    expect(
      db.listNotes(bookId: 'book-1', includeDeleted: true).single.deletedAt,
      isNotNull,
    );
  });

  test('F-110 stores Unicode and PDF highlights with validated anchors', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    db.upsertHighlight(
      const HighlightRow(
        id: 'highlight-unicode',
        bookId: 'book-1',
        editionId: 'edition-1',
        anchorType: 'unicode',
        passageId: 'passage-4',
        charStart: 2,
        charEnd: 8,
        color: 'yellow',
        updatedAt: '2026-12-22T10:00:00Z',
      ),
    );
    db.upsertHighlight(
      const HighlightRow(
        id: 'highlight-pdf',
        bookId: 'book-1',
        editionId: 'edition-1',
        anchorType: 'pdf',
        pdfPageNo: 14,
        pdfRectsNormJson: '[{"x":0.1,"y":0.2,"w":0.3,"h":0.1}]',
        color: 'green',
        updatedAt: '2026-12-22T10:01:00Z',
      ),
    );

    final rows = db.listHighlights(bookId: 'book-1');
    expect(rows, hasLength(2));
    expect(rows.first.id, 'highlight-pdf');
    expect(rows.last.charStart, 2);

    db.removeHighlight('highlight-unicode');
    expect(db.listHighlights(bookId: 'book-1'), hasLength(1));
    expect(
      db.listHighlights(bookId: 'book-1', includeDeleted: true),
      hasLength(2),
    );

    expect(
      () => db.upsertHighlight(
        const HighlightRow(
          id: 'invalid-highlight',
          bookId: 'book-1',
          editionId: 'edition-1',
          anchorType: 'unicode',
          passageId: 'passage-4',
          charStart: 8,
          charEnd: 8,
          color: 'yellow',
          updatedAt: '2026-12-22T10:02:00Z',
        ),
      ),
      throwsArgumentError,
    );
    expect(
      () => db.upsertHighlight(
        const HighlightRow(
          id: 'outside-page',
          bookId: 'book-1',
          editionId: 'edition-1',
          anchorType: 'pdf',
          pdfPageNo: 14,
          pdfRectsNormJson: '[{"x":-0.1,"y":0.2,"w":0.3,"h":0.1}]',
          color: 'green',
          updatedAt: '2026-12-22T10:03:00Z',
        ),
      ),
      throwsArgumentError,
    );
  });

  test('F-110 upserts local reading progress per book edition', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    db.upsertReadingProgress(
      const ReadingProgressRow(
        bookId: 'book-1',
        editionId: 'edition-1',
        passageId: 'passage-4',
        activeMode: 'unicode',
        scrollRatio: 0.4,
        deviceId: 'device-1',
        updatedAt: '2026-12-22T10:00:00Z',
      ),
    );
    db.upsertReadingProgress(
      const ReadingProgressRow(
        bookId: 'book-1',
        editionId: 'edition-1',
        pdfPageNo: 14,
        activeMode: 'pdf',
        scrollRatio: 0.75,
        deviceId: 'device-1',
        updatedAt: '2026-12-22T10:05:00Z',
      ),
    );

    final progress = db.getReadingProgress('book-1', editionId: 'edition-1');
    expect(progress?.activeMode, 'pdf');
    expect(progress?.pdfPageNo, 14);
    expect(progress?.scrollRatio, 0.75);
    expect(progress?.syncState, 'local_only');
  });
}
