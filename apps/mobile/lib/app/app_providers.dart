import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:maktabatul_kabeer/features/reader/page_mapping_sync.dart';
import 'package:maktabatul_kabeer/features/reader/reader_models.dart';
import 'package:maktabatul_kabeer/features/search/search_controller.dart';

final themeModeProvider = StateProvider<ReaderThemeMode>((ref) => ReaderThemeMode.light);
final localeCodeProvider = StateProvider<String>((ref) => 'ur');
final numeralStyleProvider =
    StateProvider<CitationNumeralStyle>((ref) => CitationNumeralStyle.arabicIndic);
final hideHarakatProvider = StateProvider<bool>((ref) => false);
final selectedTabProvider = StateProvider<int>((ref) => 0);

class CatalogSampleBook {
  const CatalogSampleBook({
    required this.bookId,
    required this.title,
    required this.author,
    required this.passage,
  });

  final String bookId;
  final String title;
  final String author;
  final ReaderPassage passage;
}

final sampleCatalogProvider = Provider<List<CatalogSampleBook>>((ref) {
  return const [
    CatalogSampleBook(
      bookId: 'b-bukhari',
      title: 'صحيح البخاري',
      author: 'الإمام محمد بن إسماعيل البخاري',
      passage: ReaderPassage(
        passageId: 'p-1',
        bookId: 'b-bukhari',
        editionId: 'ed-1',
        language: 'ar',
        volumeNo: 1,
        printedPageNo: 3,
        pdfPageNo: 14,
        bodyDisplay: 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى.',
        attestation: BookPrintAttestation(
          isPrintVerified: true,
          manifestSignatureVerified: false, // Strict AMD-02: must NOT show موافق للمطبوع
          editionLabel: 'Sample',
          publisherId: 'pub-sample',
          sourceHash: 'sample-hash',
        ),
        footnotes: [
          FootnoteItem(
            footnoteId: 'fn-1',
            passageId: 'p-1',
            markerIndex: 1,
            bodyDisplay: 'أخرجه البخاري في بدء الوحي، رقم الحديث: ١.',
          ),
        ],
      ),
    ),
    CatalogSampleBook(
      bookId: 'b-anwar',
      title: 'انوار الباری',
      author: 'مولانا سید احمد رضا بجنوری',
      passage: ReaderPassage(
        passageId: 'p-2',
        bookId: 'b-anwar',
        editionId: 'ed-1',
        language: 'ur',
        volumeNo: 1,
        printedPageNo: 12,
        pdfPageNo: 22,
        bodyDisplay: 'اعمال کا دارومدار نیتوں پر ہے، اور ہر شخص کے لیے وہی ہے جس کی اس نے نیت کی۔',
        attestation: BookPrintAttestation(
          isPrintVerified: false,
          manifestSignatureVerified: false,
        ),
        footnotes: [
          FootnoteItem(
            footnoteId: 'fn-2',
            passageId: 'p-2',
            markerIndex: 1,
            bodyDisplay: 'حوالہ حاشیہ: شرح حدیث النیات۔',
          ),
        ],
      ),
    ),
  ];
});

final selectedBookIndexProvider = StateProvider<int>((ref) => 0);

final pageSyncProvider = Provider<PageMappingSynchronizer>((ref) {
  return PageMappingSynchronizer(const [
    PageMappingEntry(pdfEditionId: 'pdf-1', pdfPageNo: 14, passageId: 'p-1', volumeNo: 1, printedPageNo: 3),
    PageMappingEntry(pdfEditionId: 'pdf-2', pdfPageNo: 22, passageId: 'p-2', volumeNo: 1, printedPageNo: 12),
  ]);
});

/// Lightweight local preview adapter implementing `SearchEngineBridge` until
/// the compiled Rust `flutter_rust_bridge` v2 dynamic library is attached.
class PreviewSearchEngineBridge implements SearchEngineBridge {
  PreviewSearchEngineBridge(this._catalog);
  final List<CatalogSampleBook> _catalog;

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
    return [
      DictionaryHit(
        entryId: 'dict-preview-1',
        bookId: 'dict-1',
        passageId: 'p-1',
        headwordDisplay: headword,
        rootAr: 'عمل',
        score: 1.0,
      ),
    ];
  }

  @override
  Future<List<SearchHit>> searchPassages(SearchQuery query) async {
    final needle = query.query.trim();
    return _catalog
        .where((b) =>
            b.title.contains(needle) ||
            b.passage.bodyDisplay.contains(needle) ||
            b.author.contains(needle))
        .take(query.limit)
        .map(
          (b) => SearchHit(
            bookId: b.bookId,
            passageId: b.passage.passageId,
            bodyDisplay: b.passage.bodyDisplay,
            score: 1.0,
          ),
        )
        .toList();
  }
}

final searchEngineBridgeProvider = Provider<SearchEngineBridge>((ref) {
  return PreviewSearchEngineBridge(ref.watch(sampleCatalogProvider));
});

final searchControllerProvider = Provider<TantivySearchController>((ref) {
  final ctrl = TantivySearchController(bridge: ref.watch(searchEngineBridgeProvider));
  ref.onDispose(ctrl.dispose);
  return ctrl;
});

final bookmarkedIdsProvider = StateProvider<Set<String>>((ref) => const {});
final lastCitationProvider = StateProvider<String?>((ref) => null);
