import 'package:maktabatul_kabeer/features/reader/reader_models.dart';

/// Synchronizes Unicode `passage_id` ↔ 1-based `pdf_page_no` using `page_mappings` (`T-020`).
class PageMappingSynchronizer {
  PageMappingSynchronizer(Iterable<PageMappingEntry> entries) {
    for (final e in entries) {
      _byPdfPage.putIfAbsent(e.pdfPageNo, () => []).add(e);
      if (e.passageId != null) {
        _byPassageId[e.passageId!] = e;
      }
    }
  }

  final Map<int, List<PageMappingEntry>> _byPdfPage = {};
  final Map<String, PageMappingEntry> _byPassageId = {};

  int? pdfPageForPassage(String passageId) => _byPassageId[passageId]?.pdfPageNo;

  String? firstPassageForPdfPage(int pdfPageNo) {
    final list = _byPdfPage[pdfPageNo];
    if (list == null || list.isEmpty) return null;
    for (final entry in list) {
      if (entry.passageId != null) return entry.passageId;
    }
    return null;
  }

  PageMappingEntry? printedCoordsForPdfPage(int pdfPageNo) {
    final list = _byPdfPage[pdfPageNo];
    return (list == null || list.isEmpty) ? null : list.first;
  }
}
