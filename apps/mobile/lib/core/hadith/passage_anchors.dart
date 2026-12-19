/// Lightweight edition-aware anchor stored in `book.db:passage_anchors` (`AMD-04`, `T-018`).
/// Resolves canonical `ref_uri` (e.g. `hadith:bukhari:1`, `quran:2:255`) without
/// duplicating passage text across editions.
class PassageAnchor {
  const PassageAnchor({
    required this.anchorId,
    required this.refUri,
    required this.passageId,
    this.charOffset = 0,
  });

  final String anchorId;
  final String refUri;
  final String passageId;
  final int charOffset;
}

/// Edition-scoped canonical Hadith & Ayah reference resolver (`AMD-04`).
class PassageAnchorResolver {
  PassageAnchorResolver(Iterable<PassageAnchor> anchors) {
    for (final a in anchors) {
      _byRefUri.putIfAbsent(a.refUri.toLowerCase(), () => []).add(a);
    }
  }

  final Map<String, List<PassageAnchor>> _byRefUri = {};

  /// Canonical URI helper for Hadith collections (e.g. `hadith:bukhari:1`).
  static String hadithRefUri({
    required String collectionSlug,
    required String number,
    String? scheme,
  }) {
    final base = 'hadith:${collectionSlug.trim().toLowerCase()}:${number.trim()}';
    if (scheme == null || scheme.trim().isEmpty) return base;
    return '$base@${scheme.trim().toLowerCase()}';
  }

  /// Canonical URI helper for Quran ayahs (e.g. `quran:2:255`).
  static String quranRefUri({required int surah, required int ayah}) =>
      'quran:$surah:$ayah';

  /// Resolve exact anchor(s) for a canonical URI. Returns empty list if absent.
  List<PassageAnchor> resolve(String refUri) =>
      List.unmodifiable(_byRefUri[refUri.trim().toLowerCase()] ?? const []);

  /// Resolve Hadith number with optional edition scheme fallback to base collection URI.
  List<PassageAnchor> resolveHadith({
    required String collectionSlug,
    required String number,
    String? preferredScheme,
  }) {
    if (preferredScheme != null && preferredScheme.trim().isNotEmpty) {
      final exact = resolve(
        hadithRefUri(
          collectionSlug: collectionSlug,
          number: number,
          scheme: preferredScheme,
        ),
      );
      if (exact.isNotEmpty) return exact;
    }
    return resolve(
      hadithRefUri(collectionSlug: collectionSlug, number: number),
    );
  }
}
