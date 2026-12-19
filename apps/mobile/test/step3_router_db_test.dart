import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/app/app_router.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';

void main() {
  test('Step 3 BookRouteParams parses /b/:bookId/v/:vol/p/:page accurately', () {
    final parsed = BookRouteParams.fromPathParameters({
      'bookId': 'sample-ar-001',
      'vol': '2',
      'page': '45',
    });
    expect(parsed.bookId, 'sample-ar-001');
    expect(parsed.volume, 2);
    expect(parsed.page, 45);
    expect(parsed.toLocation(), '/b/sample-ar-001/v/2/p/45');

    final clamped = BookRouteParams.fromPathParameters({
      'bookId': 'sample-ur-002',
      'vol': '0',
      'page': '-5',
    });
    expect(clamped.volume, 1);
    expect(clamped.page, 1);
  });

  testWidgets('Step 3 GoRouter navigates directly to deep link /b/:bookId/v/:vol/p/:page',
      (tester) async {
    final router = createAppRouter(
      initialLocation: '/b/sample-ar-001/v/1/p/14',
      shellBuilder: (_, tab) => Text('shell-tab-$tab'),
      readerBuilder: (_, params) => Text('reader-${params.bookId}-v${params.volume}-p${params.page}'),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('reader-sample-ar-001-v1-p14'), findsOneWidget);
  });

  test('Step 3 LocalUserDatabase handles bookmarks, history, settings & catalog (no FTS5)', () {
    final db = LocalUserDatabase.inMemory();
    addTearDown(db.close);

    db.addBookmark(const BookmarkRow(
      id: 'bm-1',
      bookId: 'sample-ar-001',
      volume: 1,
      page: 14,
      label: 'Chapter 1',
    ));
    expect(db.listBookmarks(bookId: 'sample-ar-001').single.page, 14);
    db.removeBookmark('bm-1');
    expect(db.listBookmarks(), isEmpty);

    db.addSearchQuery('گھر');
    expect(db.recentSearches(), ['گھر']);

    db.setSetting('theme_mode', 'sepia');
    expect(db.getSetting('theme_mode'), 'sepia');

    db.upsertCatalogEntry(const LocalCatalogRow(
      bookId: 'sample-ur-002',
      title: 'نمونہ اردو لغت',
      author: 'مصنف',
      language: 'ur',
      pdfPath: '/books/sample-ur-002/v1/book.pdf',
    ));
    expect(db.listCatalog().single.bookId, 'sample-ur-002');
  });
}
