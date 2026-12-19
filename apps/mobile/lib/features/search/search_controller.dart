import 'package:flutter/foundation.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';

/// Flutter query controller bound to Rust Tantivy via `SearchEngineBridge` (`T-014`).
class TantivySearchController extends ChangeNotifier {
  TantivySearchController({required this.bridge});

  final SearchEngineBridge bridge;

  TantivySearchMode _mode = TantivySearchMode.exact;
  TantivySearchMode get mode => _mode;

  bool _printVerifiedOnly = false;
  bool get printVerifiedOnly => _printVerifiedOnly;

  List<String> _scopedBookIds = const [];
  List<String> get scopedBookIds => _scopedBookIds;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  List<SearchHit> _hits = const [];
  List<SearchHit> get hits => _hits;

  List<DictionaryHit> _dictHits = const [];
  List<DictionaryHit> get dictHits => _dictHits;

  String? _error;
  String? get error => _error;

  void setMode(TantivySearchMode next) {
    if (_mode == next) return;
    _mode = next;
    notifyListeners();
  }

  void setPrintVerifiedOnly(bool value) {
    _printVerifiedOnly = value;
    notifyListeners();
  }

  void setScopedBookIds(List<String> ids) {
    _scopedBookIds = List.unmodifiable(ids);
    notifyListeners();
  }

  Future<void> runSearch(String rawQuery, {int limit = 50}) async {
    final q = rawQuery.trim();
    if (q.isEmpty) {
      _hits = const [];
      _error = null;
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _hits = await bridge.searchPassages(
        SearchQuery(
          query: q,
          mode: _mode,
          bookIdsFilter: _scopedBookIds,
          printVerifiedOnly: _printVerifiedOnly,
          limit: limit,
        ),
      );
    } catch (e) {
      _error = e.toString();
      _hits = const [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> lookupHeadword(String headword, {int limit = 20}) async {
    final q = headword.trim();
    if (q.isEmpty) {
      _dictHits = const [];
      notifyListeners();
      return;
    }
    _dictHits = await bridge.lookupDictionary(
      headword: q,
      mode: _mode,
      limit: limit,
    );
    notifyListeners();
  }
}
