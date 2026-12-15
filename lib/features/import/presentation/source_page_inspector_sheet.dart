import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/import/domain/source_highlight_locator.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';

Future<void> showSourcePageInspectorSheet(
  BuildContext context, {
  required IngestedPdfDocument document,
  required Future<Result<RenderedPagePreview>> Function(int pageNumber)
  renderPage,
  int initialPage = 1,
  String? highlightSnippet,
  String? highlightLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _SourcePageInspectorSheet(
      document: document,
      renderPage: renderPage,
      initialPage: initialPage,
      highlightSnippet: highlightSnippet,
      highlightLabel: highlightLabel,
    ),
  );
}

class _SourcePageInspectorSheet extends StatefulWidget {
  const _SourcePageInspectorSheet({
    required this.document,
    required this.renderPage,
    required this.initialPage,
    this.highlightSnippet,
    this.highlightLabel,
  });

  final IngestedPdfDocument document;
  final Future<Result<RenderedPagePreview>> Function(int pageNumber) renderPage;
  final int initialPage;
  final String? highlightSnippet;
  final String? highlightLabel;

  @override
  State<_SourcePageInspectorSheet> createState() =>
      _SourcePageInspectorSheetState();
}

class _SourcePageInspectorSheetState extends State<_SourcePageInspectorSheet> {
  late int _currentPage;
  bool _loadingImage = false;
  String? _imageError;
  ui.Image? _decodedImage;

  @override
  void initState() {
    super.initState();
    final pageCount = widget.document.pages.length;
    _currentPage = widget.initialPage.clamp(1, pageCount < 1 ? 1 : pageCount);
    unawaited(_loadPageImage(_currentPage));
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadPageImage(int pageNumber) async {
    setState(() {
      _loadingImage = true;
      _imageError = null;
    });

    final renderedResult = await widget.renderPage(pageNumber);
    if (!mounted) return;

    if (renderedResult is Failure<RenderedPagePreview>) {
      setState(() {
        _loadingImage = false;
        _imageError = renderedResult.error.message;
      });
      return;
    }

    final preview = (renderedResult as Success<RenderedPagePreview>).value;
    if (preview.width <= 0 ||
        preview.height <= 0 ||
        preview.rgbaBytes.isEmpty) {
      setState(() {
        _loadingImage = false;
        _imageError = 'Page preview is empty.';
      });
      return;
    }

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List.fromList(preview.rgbaBytes),
      preview.width,
      preview.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final image = await completer.future;

    if (!mounted || pageNumber != _currentPage) {
      image.dispose();
      return;
    }

    final previous = _decodedImage;
    setState(() {
      _decodedImage = image;
      _loadingImage = false;
    });
    previous?.dispose();
  }

  void _goToPage(int pageNumber) {
    final pageCount = widget.document.pages.length;
    final clamped = pageNumber.clamp(1, pageCount < 1 ? 1 : pageCount);
    if (clamped == _currentPage) return;
    setState(() => _currentPage = clamped);
    unawaited(_loadPageImage(clamped));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final pageCount = widget.document.pages.length;
    final currentPageObj = widget.document.pages.firstWhere(
      (p) => p.pageNumber == _currentPage,
      orElse: () => widget.document.pages.first,
    );
    final highlightBox = _currentPage == widget.initialPage
        ? SourceHighlightLocator.locateHighlight(
            page: currentPageObj,
            snippet: widget.highlightSnippet,
            label: widget.highlightLabel,
          )
        : null;

    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Source PDF', style: theme.textTheme.titleLarge),
                      Text(
                        widget.document.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (highlightBox != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: clinical.reviewBg,
                      borderRadius: BorderRadius.circular(layout.chipRadius),
                    ),
                    child: Text(
                      'Highlighted on page',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: clinical.reviewFg,
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pageCount > 1) ...[
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: _currentPage > 1
                            ? () => _goToPage(_currentPage - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        'Page $_currentPage of $pageCount',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: _currentPage < pageCount
                            ? () => _goToPage(_currentPage + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ] else
                      Text(
                        'Page 1 of 1',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: clinical.tonalCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: _buildPreviewBody(
                  theme,
                  clinical: clinical,
                  highlightBox: highlightBox,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewBody(
    ThemeData theme, {
    required AppClinicalColors clinical,
    required NormalizedHighlightBox? highlightBox,
  }) {
    if (_loadingImage) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_imageError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_imageError!, textAlign: TextAlign.center),
        ),
      );
    }
    final image = _decodedImage;
    if (image == null) {
      return Center(
        child: Text(
          'Page preview unavailable.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return InteractiveViewer(
      minScale: 1,
      maxScale: 4,
      child: Center(
        child: AspectRatio(
          aspectRatio: image.width / image.height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  RawImage(image: image, fit: BoxFit.fill),
                  if (highlightBox != null)
                    Positioned(
                      key: const ValueKey('source_highlight_overlay'),
                      left: highlightBox.left * constraints.maxWidth,
                      top: highlightBox.top * constraints.maxHeight,
                      width:
                          (highlightBox.right - highlightBox.left) *
                          constraints.maxWidth,
                      height:
                          (highlightBox.bottom - highlightBox.top) *
                          constraints.maxHeight,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: clinical.reviewFg.withValues(alpha: 0.22),
                            border: Border.all(
                              color: clinical.reviewFg,
                              width: 2,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
