import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_database_provider.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/main.dart';

class _WidgetSearchBridge implements SearchEngineBridge {
  @override
  Future<void> initEngines({
    required String passageIndexDir,
    required String dictionaryIndexDir,
  }) async {}

  @override
  Future<List<SearchHit>> searchPassages(SearchQuery query) async => const [
    SearchHit(
      bookId: 'b-bukhari',
      passageId: 'p-1',
      bodyDisplay: 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ',
      score: 1,
    ),
  ];

  @override
  Future<List<DictionaryHit>> lookupDictionary({
    required String headword,
    required TantivySearchMode mode,
    int limit = 20,
  }) async => const [];
}

void main() {
  testWidgets(
    'Track C 4-tab RTL shell navigates Library -> Search -> Reader -> Settings',
    (tester) async {
      final database = LocalUserDatabase.inMemory();
      addTearDown(database.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localUserDatabaseProvider.overrideWith((ref) async => database),
            searchEngineBridgeProvider.overrideWithValue(_WidgetSearchBridge()),
          ],
          child: const MaktabatulKabeerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Library tab shows books and strictly suppresses unverified موافق للمطبوع
      expect(find.textContaining('صحيح البخاري'), findsOneWidget);
      expect(find.textContaining('موافق للمطبوع'), findsNothing);
      expect(AppThemeTokens.urduFontFamily, 'Mehr Nastaliq Web');

      // Switch to Search tab
      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'البخاري');
      await tester.tap(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byIcon(Icons.search),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('نتیجہ'), findsOneWidget);
      // M-02 zero-jargon: search result shows book title instead of raw bookId
      expect(find.textContaining('b-bukhari'), findsNothing);
      expect(find.textContaining('صحيح البخاري'), findsWidgets);

      // Switch to Reader tab
      await tester.tap(find.byIcon(Icons.menu_book_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('footnotes_panel')), findsOneWidget);

      // Switch to Notes / Settings tab and toggle AMOLED theme & English locale
      await tester.tap(find.byIcon(Icons.tune_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('theme_amoled')));
      await tester.tap(find.byKey(const Key('locale_en')));
      await tester.pumpAndSettle();
      expect(find.text('Library'), findsOneWidget);
    },
  );

  testWidgets(
    'M-06/M-07 Reader and Notes/Settings persist bookmarks, highlights, notes, and autosave resume',
    (tester) async {
      final database = LocalUserDatabase.inMemory();
      addTearDown(database.close);

      database.upsertHighlight(
        HighlightRow(
          id: 'hl-1',
          bookId: 'b-bukhari',
          editionId: 'ed-1',
          anchorType: 'unicode',
          passageId: 'p-1',
          charStart: 0,
          charEnd: 15,
          color: '#FFFF00',
          updatedAt: '2026-12-23T17:00:00Z',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localUserDatabaseProvider.overrideWith((ref) async => database),
            searchEngineBridgeProvider.overrideWithValue(_WidgetSearchBridge()),
          ],
          child: const MaktabatulKabeerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Reader tab (triggers autosave session) and bookmark + add note + copy citation
      await tester.tap(find.byIcon(Icons.menu_book_outlined));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.bookmark_border));
      await tester.pumpAndSettle();
      expect(database.listBookmarks(bookId: 'b-bukhari'), hasLength(1));

      await tester.tap(find.byIcon(Icons.note_add_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'حدیث نیت کا اہم فائدہ',
      );
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(database.listNotes(bookId: 'b-bukhari'), hasLength(1));

      await tester.tap(find.byIcon(Icons.format_quote_outlined));
      await tester.pumpAndSettle();
      expect(find.text('حوالہ کاپی ہو گیا۔'), findsOneWidget);

      // Verify autosave reading session was persisted
      expect(database.getAutosaveReadingSession(), isNotNull);

      // Switch to Notes / Settings tab and verify localized labels, highlight display, and deletion
      await tester.tap(find.byIcon(Icons.tune_outlined));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('جلد ١ · صفحہ ٣'), 200);
      expect(find.text('جلد ١ · صفحہ ٣'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('highlight_tile_hl-1')),
        200,
      );
      expect(find.byKey(const Key('highlight_tile_hl-1')), findsOneWidget);
      expect(find.textContaining('#FFFF00'), findsNothing);

      await tester.tap(find.byKey(const Key('delete_highlight_hl-1')));
      await tester.pumpAndSettle();
      expect(database.listHighlights(bookId: 'b-bukhari'), isEmpty);
      expect(find.byKey(const Key('highlight_tile_hl-1')), findsNothing);

      await tester.scrollUntilVisible(find.text('آخری حوالہ'), 200);
      expect(find.text('آخری حوالہ'), findsOneWidget);
    },
  );
}
