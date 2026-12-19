/// Tantivy-exclusive search mode (`T-011`–`T-014`).
/// Both modes preserve `ہ` (U+06C1), `ھ` (U+06BE), and `ة` (U+0629) distinct.
enum TantivySearchMode {
  exact,
  broad,
}

class SearchQuery {
  const SearchQuery({
    required this.query,
    this.mode = TantivySearchMode.exact,
    this.bookIdsFilter = const [],
    this.printVerifiedOnly = false,
    this.limit = 50,
  });

  final String query;
  final TantivySearchMode mode;
  final List<String> bookIdsFilter;
  final bool printVerifiedOnly;
  final int limit;
}

class SearchHit {
  const SearchHit({
    required this.bookId,
    required this.passageId,
    required this.bodyDisplay,
    required this.score,
  });

  final String bookId;
  final String passageId;
  final String bodyDisplay;
  final double score;
}

class DictionaryHit {
  const DictionaryHit({
    required this.entryId,
    required this.bookId,
    required this.passageId,
    required this.headwordDisplay,
    required this.score,
    this.rootAr,
  });

  final String entryId;
  final String bookId;
  final String passageId;
  final String headwordDisplay;
  final String? rootAr;
  final double score;
}

/// Abstract bridge backed in production by `flutter_rust_bridge` v2 (`native_bridge`).
abstract interface class SearchEngineBridge {
  Future<void> initEngines({
    required String passageIndexDir,
    required String dictionaryIndexDir,
  });

  Future<List<SearchHit>> searchPassages(SearchQuery query);

  Future<List<DictionaryHit>> lookupDictionary({
    required String headword,
    required TantivySearchMode mode,
    int limit = 20,
  });
}
