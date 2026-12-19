import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/features/search/search_controller.dart';

class _FakeTantivyBridge implements SearchEngineBridge {
  SearchQuery? lastQuery;
  String? lastHeadword;
  TantivySearchMode? lastDictMode;

  @override
  Future<void> initEngines({
    required String passageIndexDir,
    required String dictionaryIndexDir,
  }) async {}

  @override
  Future<List<DictionaryHit>> lookupDictionary({
    required String headword,
    required TantivySearchMode mode,
    int limit = 20,
  }) async {
    lastHeadword = headword;
    lastDictMode = mode;
    return [
      DictionaryHit(
        entryId: 'e-1',
        bookId: 'dict-1',
        passageId: 'p-1',
        headwordDisplay: headword,
        rootAr: 'كتب',
        score: 4.2,
      ),
    ];
  }

  @override
  Future<List<SearchHit>> searchPassages(SearchQuery query) async {
    lastQuery = query;
    return const [
      SearchHit(
        bookId: 'b1',
        passageId: 'p1',
        bodyDisplay: 'گھر اور ہفتہ',
        score: 3.1,
      ),
    ];
  }
}

void main() {
  test('T-014 TantivySearchController forwards exact/broad modes and scopes', () async {
    final bridge = _FakeTantivyBridge();
    final ctrl = TantivySearchController(bridge: bridge);

    ctrl.setMode(TantivySearchMode.broad);
    ctrl.setPrintVerifiedOnly(true);
    ctrl.setScopedBookIds(['b1', 'b2']);

    await ctrl.runSearch('گھر');
    expect(bridge.lastQuery?.mode, TantivySearchMode.broad);
    expect(bridge.lastQuery?.printVerifiedOnly, isTrue);
    expect(bridge.lastQuery?.bookIdsFilter, ['b1', 'b2']);
    expect(ctrl.hits.length, 1);

    await ctrl.lookupHeadword('کتاب');
    expect(bridge.lastHeadword, 'کتاب');
    expect(bridge.lastDictMode, TantivySearchMode.broad);
    expect(ctrl.dictHits.first.rootAr, 'كتب');
  });
}
