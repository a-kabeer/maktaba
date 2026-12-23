import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/search/frb_search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/src/rust/api.dart';

void main() {
  late Directory supportDirectory;

  setUp(() async {
    supportDirectory = await Directory.systemTemp.createTemp(
      'maktabatul-frb-test-',
    );
  });

  tearDown(() async {
    await supportDirectory.delete(recursive: true);
  });

  test('initializes once and maps passage and dictionary results', () async {
    var libraryInitializations = 0;
    var engineInitializations = 0;
    String? passageDirectory;
    String? dictionaryDirectory;
    String? lastQuery;
    bool? lastBroadMode;
    bool? lastDictionaryBroadMode;
    List<String>? lastBookFilter;
    bool? lastPrintVerifiedOnly;
    int? lastPassageLimit;
    String? lastHeadword;
    int? lastDictionaryLimit;

    final bridge = FrbSearchEngineBridge(
      supportDirectoryProvider: () async => supportDirectory,
      rustLibraryInitializer: () async {
        libraryInitializations++;
      },
      engineInitializer: ({required passageDir, required dictDir}) async {
        engineInitializations++;
        passageDirectory = passageDir;
        dictionaryDirectory = dictDir;
      },
      passageSearcher:
          ({
            required query,
            required broadMode,
            required bookIdsFilter,
            required printVerifiedOnly,
            required limit,
          }) async {
            lastQuery = query;
            lastBroadMode = broadMode;
            lastBookFilter = bookIdsFilter;
            lastPrintVerifiedOnly = printVerifiedOnly;
            lastPassageLimit = limit;
            return const [
              SearchHitDto(
                bookId: 'book-1',
                passageId: 'passage-1',
                bodyDisplay: 'متنِ آزمائش',
                score: 3.5,
              ),
            ];
          },
      dictionaryLookup:
          ({required headword, required broadMode, required limit}) async {
            lastHeadword = headword;
            lastDictionaryBroadMode = broadMode;
            lastDictionaryLimit = limit;
            return const [
              DictionaryHitDto(
                entryId: 'entry-1',
                bookId: 'dictionary-1',
                passageId: 'passage-2',
                headwordDisplay: 'كِتَاب',
                rootAr: 'كتب',
                score: 2.25,
              ),
            ];
          },
    );

    final results = await Future.wait<Object>([
      bridge.searchPassages(
        const SearchQuery(
          query: 'کتاب',
          mode: TantivySearchMode.broad,
          bookIdsFilter: ['book-1', 'book-2'],
          printVerifiedOnly: true,
          limit: 17,
        ),
      ),
      bridge.lookupDictionary(
        headword: 'كتاب',
        mode: TantivySearchMode.exact,
        limit: 9,
      ),
    ]);

    final passages = results[0] as List<SearchHit>;
    final dictionary = results[1] as List<DictionaryHit>;

    expect(libraryInitializations, 1);
    expect(engineInitializations, 1);
    expect(Directory(passageDirectory!).existsSync(), isTrue);
    expect(Directory(dictionaryDirectory!).existsSync(), isTrue);
    expect(
      passageDirectory,
      contains('search-index${Platform.pathSeparator}passages'),
    );
    expect(
      dictionaryDirectory,
      contains('search-index${Platform.pathSeparator}dictionary'),
    );
    expect(lastQuery, 'کتاب');
    expect(lastBroadMode, isTrue);
    expect(lastDictionaryBroadMode, isFalse);
    expect(lastBookFilter, ['book-1', 'book-2']);
    expect(lastPrintVerifiedOnly, isTrue);
    expect(lastPassageLimit, 17);
    expect(lastHeadword, 'كتاب');
    expect(lastDictionaryLimit, 9);
    expect(passages, hasLength(1));
    expect(passages.single.bookId, 'book-1');
    expect(passages.single.passageId, 'passage-1');
    expect(passages.single.bodyDisplay, 'متنِ آزمائش');
    expect(passages.single.score, 3.5);
    expect(dictionary, hasLength(1));
    expect(dictionary.single.entryId, 'entry-1');
    expect(dictionary.single.bookId, 'dictionary-1');
    expect(dictionary.single.passageId, 'passage-2');
    expect(dictionary.single.headwordDisplay, 'كِتَاب');
    expect(dictionary.single.rootAr, 'كتب');
    expect(dictionary.single.score, 2.25);
  });

  test(
    'forwards explicit index directories and rejects a second index pair',
    () async {
      var libraryInitializations = 0;
      var engineInitializations = 0;
      final bridge = FrbSearchEngineBridge(
        rustLibraryInitializer: () async {
          libraryInitializations++;
        },
        engineInitializer: ({required passageDir, required dictDir}) async {
          engineInitializations++;
        },
      );
      final passageDirectory =
          '${supportDirectory.path}${Platform.pathSeparator}p';
      final dictionaryDirectory =
          '${supportDirectory.path}${Platform.pathSeparator}d';

      await bridge.initEngines(
        passageIndexDir: passageDirectory,
        dictionaryIndexDir: dictionaryDirectory,
      );
      await bridge.initEngines(
        passageIndexDir: passageDirectory,
        dictionaryIndexDir: dictionaryDirectory,
      );

      expect(libraryInitializations, 1);
      expect(engineInitializations, 1);
      await expectLater(
        bridge.initEngines(
          passageIndexDir:
              '${supportDirectory.path}${Platform.pathSeparator}other-p',
          dictionaryIndexDir: dictionaryDirectory,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );
}
