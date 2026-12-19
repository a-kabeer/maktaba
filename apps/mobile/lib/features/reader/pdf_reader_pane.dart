import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

/// High-performance PDFium reader pane (`pdfrx`, MIT) synced to the route's `:page`.
class PdfReaderPane extends StatefulWidget {
  const PdfReaderPane({
    super.key,
    required this.filePath,
    required this.initialPage,
    this.onPageChanged,
  });

  final String filePath;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;

  @override
  State<PdfReaderPane> createState() => _PdfReaderPaneState();
}

class _PdfReaderPaneState extends State<PdfReaderPane> {
  final PdfViewerController _controller = PdfViewerController();

  @override
  void didUpdateWidget(covariant PdfReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPage != widget.initialPage && _controller.isReady) {
      _controller.goToPage(pageNumber: widget.initialPage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PdfViewer.file(
          widget.filePath,
          controller: _controller,
          initialPageNumber: widget.initialPage < 1 ? 1 : widget.initialPage,
          params: PdfViewerParams(
            onPageChanged: (pageNumber) {
              if (pageNumber != null) {
                widget.onPageChanged?.call(pageNumber);
              }
            },
          ),
        ),
        PositionedDirectional(
          end: 12,
          bottom: 12,
          child: Card(
            elevation: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () {
                    final cur = _controller.pageNumber ?? widget.initialPage;
                    if (cur > 1) _controller.goToPage(pageNumber: cur - 1);
                  },
                ),
                IconButton(
                  tooltip: 'Zoom out',
                  icon: const Icon(Icons.zoom_out),
                  onPressed: () => _controller.zoomDown(),
                ),
                IconButton(
                  tooltip: 'Zoom in',
                  icon: const Icon(Icons.zoom_in),
                  onPressed: () => _controller.zoomUp(),
                ),
                IconButton(
                  tooltip: 'Next page',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () {
                    final cur = _controller.pageNumber ?? widget.initialPage;
                    _controller.goToPage(pageNumber: cur + 1);
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
