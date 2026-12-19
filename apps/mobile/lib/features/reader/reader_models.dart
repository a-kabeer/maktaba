import 'package:maktabatul_kabeer/core/verification/print_verification.dart';

enum ReaderContentMode { unicode, pdf }

class FootnoteItem {
  const FootnoteItem({
    required this.footnoteId,
    required this.passageId,
    required this.markerIndex,
    required this.bodyDisplay,
  });

  final String footnoteId;
  final String passageId;
  final int markerIndex;
  final String bodyDisplay;
}

class ReaderPassage {
  const ReaderPassage({
    required this.passageId,
    required this.bookId,
    required this.editionId,
    required this.language,
    required this.bodyDisplay,
    required this.attestation,
    this.volumeNo,
    this.printedPageNo,
    this.pdfPageNo,
    this.footnotes = const [],
  });

  final String passageId;
  final String bookId;
  final String editionId;
  final String language; // 'ar' | 'ur' | 'en'
  final String bodyDisplay;
  final BookPrintAttestation attestation;
  final int? volumeNo;
  final int? printedPageNo;
  final int? pdfPageNo;
  final List<FootnoteItem> footnotes;
}

/// Canonical `page_mappings` record syncing Unicode passages ↔ PDF pages (`T-020`).
class PageMappingEntry {
  const PageMappingEntry({
    required this.pdfEditionId,
    required this.pdfPageNo,
    this.passageId,
    this.volumeNo,
    this.printedPageNo,
  });

  final String pdfEditionId;
  final int pdfPageNo;
  final String? passageId;
  final int? volumeNo;
  final int? printedPageNo;
}

/// Annotation hook callbacks for bookmarks, highlights, and notes (`T-020`).
class AnnotationHooks {
  const AnnotationHooks({
    this.onToggleBookmark,
    this.onAddHighlight,
    this.onAddNote,
    this.onCopyCitation,
  });

  final void Function(ReaderPassage passage)? onToggleBookmark;
  final void Function(ReaderPassage passage, int scalarStart, int scalarEnd, String colorHex)? onAddHighlight;
  final void Function(ReaderPassage passage, String markdownBody)? onAddNote;
  final void Function(ReaderPassage passage, String formattedCitation)? onCopyCitation;
}
