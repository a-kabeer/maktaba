import 'package:maktabatul_kabeer/core/catalog/catalog_repository.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';

enum ReaderContentMode { unicode, pdf }

/// Format-aware ready states (`docs/08` Domain 3.4, `F-106` AC #1).
enum ReaderReadyState { readyUnicode, readyPdf, readyHybrid, readyPdfWithToc }

/// Reader failure states (`docs/08` Domain 3.4, `F-106` AC #4).
enum ReaderFailureState {
  bookCorruptRecovery,
  pdfArtifactMissing,
  pdfRenderError,
}

/// RAM-aware `pdfrx` render DPI cap (`F-106` AC #3): <= 3 GB -> 150 DPI, > 3 GB -> 300 DPI.
int maxPdfRenderDpiForRam(double deviceRamGb) => deviceRamGb <= 3.0 ? 150 : 300;

/// Format-conditional control visibility matrix (`docs/07` Section 5.2, `F-106` AC #1–#2).
class ReaderControlVisibility {
  const ReaderControlVisibility({
    required this.showHarakatToggle,
    required this.showUnicodeSelection,
    required this.showInBookUnicodeSearch,
    required this.showDictionaryLookup,
    required this.showPdfAnnotations,
    required this.showModeSwitch,
    required this.showFootnotes,
    required this.showToc,
    required this.showHawalaCitation,
  });

  final bool showHarakatToggle;
  final bool showUnicodeSelection;
  final bool showInBookUnicodeSearch;
  final bool showDictionaryLookup;
  final bool showPdfAnnotations;
  final bool showModeSwitch;
  final bool showFootnotes;
  final bool showToc;
  final bool showHawalaCitation;

  factory ReaderControlVisibility.forFormat(
    BookFormat format, {
    ReaderContentMode activeHybridMode = ReaderContentMode.unicode,
    bool hasVerifiedPageMapping = false,
    bool hasStructuredFootnotes = false,
    bool hasTocNodes = false,
  }) {
    final isUnicodeActive =
        format == BookFormat.unicode ||
        (format == BookFormat.hybridPdfUnicode &&
            activeHybridMode == ReaderContentMode.unicode);
    final isPdfActive =
        format == BookFormat.pdfOnly ||
        format == BookFormat.pdfWithTocIndex ||
        (format == BookFormat.hybridPdfUnicode &&
            activeHybridMode == ReaderContentMode.pdf);

    return ReaderControlVisibility(
      showHarakatToggle: isUnicodeActive,
      showUnicodeSelection: isUnicodeActive,
      showInBookUnicodeSearch: isUnicodeActive,
      showDictionaryLookup: isUnicodeActive,
      showPdfAnnotations: isPdfActive,
      showModeSwitch:
          format == BookFormat.hybridPdfUnicode && hasVerifiedPageMapping,
      showFootnotes: hasStructuredFootnotes,
      showToc: format == BookFormat.pdfWithTocIndex || hasTocNodes,
      showHawalaCitation: true,
    );
  }
}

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
    this.onProgressChanged,
  });

  final void Function(ReaderPassage passage)? onToggleBookmark;
  final void Function(
    ReaderPassage passage,
    int scalarStart,
    int scalarEnd,
    String colorHex,
  )?
  onAddHighlight;
  final void Function(ReaderPassage passage, String markdownBody)? onAddNote;
  final void Function(ReaderPassage passage, String formattedCitation)?
  onCopyCitation;
  final void Function(
    ReaderPassage passage,
    ReaderContentMode mode,
    double scrollRatio,
  )?
  onProgressChanged;
}
