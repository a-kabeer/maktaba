import 'dart:io';

import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/src/rust/api.dart' as rust_api;
import 'package:maktabatul_kabeer/src/rust/frb_generated.dart';
import 'package:path_provider/path_provider.dart';

typedef RustEngineInitializer = Future<void> Function({
  required String passageDir,
  required String dictDir,
});

typedef RustPassageSearcher = Future<List<rust_api.SearchHitDto>> Function({
  required String query,
  required bool broadMode,
  required List<String> bookIdsFilter,
  required bool printVerifiedOnly,
  required int limit,
});

typedef RustDictionaryLookup =
    Future<List<rust_api.DictionaryHitDto>> Function({
      required String headword,
      required bool broadMode,
      required int limit,
    });

/// Production [SearchEngineBridge] backed by the generated FRB v2 bindings.
///
/// The native library and its two indexes are initialized lazily on the first
/// search. Index files live in the app-private support directory, not beside
/// the application bundle.
class FrbSearchEngineBridge implements SearchEngineBridge {
  FrbSearchEngineBridge({
    Future<Directory> Function()? supportDirectoryProvider,
    Future<void> Function()? rustLibraryInitializer,
    RustEngineInitializer? engineInitializer,
    RustPassageSearcher? passageSearcher,
    RustDictionaryLookup? dictionaryLookup,
  }) : _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _rustLibraryInitializer = rustLibraryInitializer ?? RustLib.init,
       _engineInitializer = engineInitializer ?? rust_api.initTantivyEngines,
       _passageSearcher = passageSearcher ?? rust_api.searchPassages,
       _dictionaryLookup = dictionaryLookup ?? rust_api.lookupDictionary;

  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<void> Function() _rustLibraryInitializer;
  final RustEngineInitializer _engineInitializer;
  final RustPassageSearcher _passageSearcher;
  final RustDictionaryLookup _dictionaryLookup;

  Future<void>? _initialization;
  (String, String)? _indexPaths;

  @override
  Future<void> initEngines({
    required String passageIndexDir,
    required String dictionaryIndexDir,
  }) {
    final passagePath = Directory(passageIndexDir).absolute.path;
    final dictionaryPath = Directory(dictionaryIndexDir).absolute.path;
    final configuredPaths = _indexPaths;
    if (configuredPaths != null &&
        configuredPaths != (passagePath, dictionaryPath)) {
      return Future<void>.error(
        StateError('Search indexes have already been initialized elsewhere.'),
      );
    }
    return _initializeOnce(() => _initializeAt(passagePath, dictionaryPath));
  }

  Future<void> _ensureInitialized() {
    return _initializeOnce(() async {
      final supportDirectory = await _supportDirectoryProvider();
      final separator = Platform.pathSeparator;
      final searchDirectory =
          '${supportDirectory.path}${separator}search-index';
      await _initializeAt(
        '$searchDirectory${separator}passages',
        '$searchDirectory${separator}dictionary',
      );
    });
  }

  Future<void> _initializeOnce(Future<void> Function() initialize) {
    final existing = _initialization;
    if (existing != null) return existing;

    late final Future<void> pending;
    pending = initialize().catchError((Object error, StackTrace stackTrace) {
      if (identical(_initialization, pending)) {
        _initialization = null;
        _indexPaths = null;
      }
      Error.throwWithStackTrace(error, stackTrace);
    });
    _initialization = pending;
    return pending;
  }

  Future<void> _initializeAt(String passagePath, String dictionaryPath) async {
    final paths = (passagePath, dictionaryPath);
    final configuredPaths = _indexPaths;
    if (configuredPaths != null && configuredPaths != paths) {
      throw StateError(
        'Search indexes have already been initialized elsewhere.',
      );
    }
    _indexPaths = paths;

    await Directory(passagePath).create(recursive: true);
    await Directory(dictionaryPath).create(recursive: true);
    await _rustLibraryInitializer();
    await _engineInitializer(passageDir: passagePath, dictDir: dictionaryPath);
  }

  @override
  Future<List<SearchHit>> searchPassages(SearchQuery query) async {
    await _ensureInitialized();
    final hits = await _passageSearcher(
      query: query.query,
      broadMode: query.mode == TantivySearchMode.broad,
      bookIdsFilter: query.bookIdsFilter,
      printVerifiedOnly: query.printVerifiedOnly,
      limit: query.limit,
    );
    return hits
        .map(
          (hit) => SearchHit(
            bookId: hit.bookId,
            passageId: hit.passageId,
            bodyDisplay: hit.bodyDisplay,
            score: hit.score,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<List<DictionaryHit>> lookupDictionary({
    required String headword,
    required TantivySearchMode mode,
    int limit = 20,
  }) async {
    await _ensureInitialized();
    final hits = await _dictionaryLookup(
      headword: headword,
      broadMode: mode == TantivySearchMode.broad,
      limit: limit,
    );
    return hits
        .map(
          (hit) => DictionaryHit(
            entryId: hit.entryId,
            bookId: hit.bookId,
            passageId: hit.passageId,
            headwordDisplay: hit.headwordDisplay,
            rootAr: hit.rootAr,
            score: hit.score,
          ),
        )
        .toList(growable: false);
  }
}
