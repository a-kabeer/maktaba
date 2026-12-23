import 'package:flutter/material.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:maktabatul_kabeer/features/reader/page_mapping_sync.dart';
import 'package:maktabatul_kabeer/features/reader/reader_models.dart';

/// Interactive bilingual reader view (`T-020`) consuming `theme_tokens.g.dart`
/// with:
/// - 4-theme support (`light`, `sepia`, `dark`, `amoled`)
/// - Strict `AMD-02` `PrintVerificationBadge` (`موافق للمطبوع` guardrail)
/// - Separated `حواشی` (footnotes) panel
/// - `page_mappings` Unicode ↔ PDF synchronization
/// - Bookmark, highlight, note & `حوالہ` Copy-with-Citation hooks
class InteractiveReaderView extends StatefulWidget {
  const InteractiveReaderView({
    super.key,
    required this.bookTitle,
    required this.passage,
    required this.themeMode,
    required this.localizations,
    required this.pageSync,
    this.initialMode = ReaderContentMode.unicode,
    this.isBookmarked = false,
    this.authorName,
    this.hideHarakat = false,
    this.numeralStyle = CitationNumeralStyle.western,
    this.annotations = const AnnotationHooks(),
  });

  final String bookTitle;
  final String? authorName;
  final ReaderPassage passage;
  final ReaderThemeMode themeMode;
  final AppLocalizations localizations;
  final PageMappingSynchronizer pageSync;
  final ReaderContentMode initialMode;
  final bool isBookmarked;
  final bool hideHarakat;
  final CitationNumeralStyle numeralStyle;
  final AnnotationHooks annotations;

  @override
  State<InteractiveReaderView> createState() => _InteractiveReaderViewState();
}

class _InteractiveReaderViewState extends State<InteractiveReaderView> {
  late ReaderContentMode _mode = widget.initialMode;
  bool _showFootnotes = true;
  TextSelection _selection = const TextSelection.collapsed(offset: -1);

  @override
  void didUpdateWidget(covariant InteractiveReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMode != widget.initialMode) {
      _mode = widget.initialMode;
    }
  }

  Future<void> _promptAddNote() async {
    final body = await showDialog<String>(
      context: context,
      builder: (_) => _AddNoteDialog(
        title: widget.localizations.addNoteLabel,
        hintText: widget.localizations.noteHint,
        cancelLabel: widget.localizations.cancelLabel,
        saveLabel: widget.localizations.saveLabel,
      ),
    );
    if (!mounted) return;
    final trimmed = body?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      widget.annotations.onAddNote?.call(widget.passage, trimmed);
    }
  }

  void _addSelectedHighlight(String displayBody) {
    if (_mode != ReaderContentMode.unicode ||
        widget.hideHarakat ||
        _selection.isCollapsed ||
        _selection.start < 0 ||
        _selection.end > displayBody.length) {
      return;
    }
    final scalarStart = displayBody.substring(0, _selection.start).runes.length;
    final scalarEnd = displayBody.substring(0, _selection.end).runes.length;
    if (scalarEnd <= scalarStart) return;
    widget.annotations.onAddHighlight?.call(
      widget.passage,
      scalarStart,
      scalarEnd,
      '#FFFF00',
    );
    setState(() => _selection = const TextSelection.collapsed(offset: -1));
  }

  void _reportProgress(ScrollMetrics? metrics) {
    final maxExtent = metrics?.maxScrollExtent ?? 0.0;
    final pixels = metrics?.pixels ?? 0.0;
    final ratio = maxExtent <= 0
        ? 0.0
        : (pixels / maxExtent).clamp(0.0, 1.0).toDouble();
    widget.annotations.onProgressChanged?.call(widget.passage, _mode, ratio);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppThemeEngine.paletteFor(widget.themeMode);
    final l10n = widget.localizations;
    final syncedPdfPage =
        widget.pageSync.pdfPageForPassage(widget.passage.passageId) ??
        widget.passage.pdfPageNo;

    final bodyStyle = switch (widget.passage.language) {
      'ur' => AppThemeEngine.urduProseStyle(widget.themeMode),
      'ar' => AppThemeEngine.arabicReadingStyle(widget.themeMode),
      _ => AppThemeEngine.englishStyle(widget.themeMode),
    };

    final displayBody = stripHarakatForDisplay(
      widget.passage.bodyDisplay,
      hideHarakat: widget.hideHarakat,
    );

    return Directionality(
      textDirection: l10n.textDirection,
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(
          title: Text(
            bidiIsolate(widget.bookTitle),
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (syncedPdfPage != null)
              IconButton(
                tooltip: _mode == ReaderContentMode.unicode
                    ? l10n.switchPdfLabel
                    : l10n.switchUnicodeLabel,
                constraints: const BoxConstraints(
                  minWidth: AppThemeTokens.minTouchTargetPx,
                  minHeight: AppThemeTokens.minTouchTargetPx,
                ),
                icon: Icon(
                  _mode == ReaderContentMode.unicode
                      ? Icons.picture_as_pdf_outlined
                      : Icons.menu_book_outlined,
                ),
                onPressed: () {
                  setState(() {
                    _mode = _mode == ReaderContentMode.unicode
                        ? ReaderContentMode.pdf
                        : ReaderContentMode.unicode;
                  });
                  _selection = const TextSelection.collapsed(offset: -1);
                  _reportProgress(null);
                },
              ),
            if (widget.annotations.onAddHighlight != null &&
                _mode == ReaderContentMode.unicode)
              IconButton(
                tooltip: l10n.addHighlightLabel,
                constraints: const BoxConstraints(
                  minWidth: AppThemeTokens.minTouchTargetPx,
                  minHeight: AppThemeTokens.minTouchTargetPx,
                ),
                icon: const Icon(Icons.highlight_outlined),
                onPressed: widget.hideHarakat || _selection.isCollapsed
                    ? null
                    : () => _addSelectedHighlight(displayBody),
              ),
            if (widget.annotations.onAddNote != null)
              IconButton(
                tooltip: l10n.addNoteLabel,
                constraints: const BoxConstraints(
                  minWidth: AppThemeTokens.minTouchTargetPx,
                  minHeight: AppThemeTokens.minTouchTargetPx,
                ),
                icon: const Icon(Icons.note_add_outlined),
                onPressed: _promptAddNote,
              ),
            IconButton(
              tooltip: l10n.bookmarkLabel,
              constraints: const BoxConstraints(
                minWidth: AppThemeTokens.minTouchTargetPx,
                minHeight: AppThemeTokens.minTouchTargetPx,
              ),
              icon: Icon(
                widget.isBookmarked ? Icons.bookmark : Icons.bookmark_border,
              ),
              onPressed: () =>
                  widget.annotations.onToggleBookmark?.call(widget.passage),
            ),
            IconButton(
              tooltip: l10n.copyCitationLabel,
              constraints: const BoxConstraints(
                minWidth: AppThemeTokens.minTouchTargetPx,
                minHeight: AppThemeTokens.minTouchTargetPx,
              ),
              icon: const Icon(Icons.format_quote_outlined),
              onPressed: () {
                final citation = l10n.formatHawalaCitation(
                  bookTitle: widget.bookTitle,
                  authorName: widget.authorName,
                  quoteText: widget.passage.bodyDisplay,
                  volumeNo: widget.passage.volumeNo,
                  printedPageNo: widget.passage.printedPageNo,
                  attestation: widget.passage.attestation,
                  numeralStyle: widget.numeralStyle,
                );
                widget.annotations.onCopyCitation?.call(
                  widget.passage,
                  citation,
                );
              },
            ),
          ],
        ),
        body: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollEndNotification) {
              _reportProgress(notification.metrics);
            }
            return false;
          },
          child: ListView(
            padding: const EdgeInsetsDirectional.all(16),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: PrintVerificationBadge(
                  attestation: widget.passage.attestation,
                  themeMode: widget.themeMode,
                  localeCode: l10n.localeCode,
                ),
              ),
              const SizedBox(height: 12),
              if (_mode == ReaderContentMode.unicode)
                SelectableText(
                  displayBody,
                  textAlign: TextAlign.start,
                  style: bodyStyle,
                  onSelectionChanged: (selection, _) =>
                      setState(() => _selection = selection),
                )
              else
                Container(
                  key: const Key('pdf_sync_placeholder'),
                  padding: const EdgeInsetsDirectional.all(20),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: palette.textSecondary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        color: palette.accent,
                        size: 32,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.pdfPageLabel(
                          syncedPdfPage ?? 1,
                          numeralStyle: widget.numeralStyle,
                        ),
                        style: l10n.localeCode == 'en'
                            ? AppThemeEngine.englishStyle(
                                widget.themeMode,
                                fontWeight: FontWeight.w600,
                              )
                            : AppThemeEngine.arabicUiStyle(
                                widget.themeMode,
                                fontWeight: FontWeight.w600,
                              ),
                      ),
                    ],
                  ),
                ),
              if (widget.passage.footnotes.isNotEmpty) ...[
                const SizedBox(height: 20),
                InkWell(
                  onTap: () => setState(() => _showFootnotes = !_showFootnotes),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Text(
                          l10n.footnotesTitle,
                          style: AppThemeEngine.arabicUiStyle(
                            widget.themeMode,
                            fontWeight: FontWeight.w600,
                            color: palette.accent,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          _showFootnotes
                              ? Icons.expand_less
                              : Icons.expand_more,
                          color: palette.accent,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showFootnotes)
                  Container(
                    key: const Key('footnotes_panel'),
                    padding: const EdgeInsetsDirectional.all(12),
                    decoration: BoxDecoration(
                      color: palette.footnoteBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final fn in widget.passage.footnotes)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              bottom: 8,
                            ),
                            child: Text(
                              '(¬${formatNumerals(fn.markerIndex, widget.numeralStyle)}) ${fn.bodyDisplay}',
                              style: bodyStyle.copyWith(
                                fontSize: (bodyStyle.fontSize ?? 18) * 0.85,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AddNoteDialog extends StatefulWidget {
  const _AddNoteDialog({
    required this.title,
    required this.hintText,
    required this.cancelLabel,
    required this.saveLabel,
  });

  final String title;
  final String hintText;
  final String cancelLabel;
  final String saveLabel;

  @override
  State<_AddNoteDialog> createState() => _AddNoteDialogState();
}

class _AddNoteDialogState extends State<_AddNoteDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        textInputAction: TextInputAction.newline,
        decoration: InputDecoration(hintText: widget.hintText),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.saveLabel),
        ),
      ],
    );
  }
}
