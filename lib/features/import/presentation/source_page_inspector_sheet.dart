import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

Future<void> showSourcePageInspectorSheet(
  BuildContext context, {
  required IngestedPdfDocument document,
  required Future<Result<RenderedPagePreview>> Function(int pageNumber)
  renderPage,
  int initialPage = 1,
  String? highlightSnippet,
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
    ),
  );
}

class _SourcePageInspectorSheet extends StatefulWidget {
  const _SourcePageInspectorSheet({
    required this.document,
    required this.renderPage,
    required this.initialPage,
    this.highlightSnippet,
  });

  final IngestedPdfDocument document;
  final Future<Result<RenderedPagePreview>> Function(int pageNumber) renderPage;
  final int initialPage;
  final String? highlightSnippet;

  @override
  State<_SourcePageInspectorSheet> createState() =>
      _SourcePageInspectorSheetState();
}

class _SourcePageInspectorSheetState extends State<_SourcePageInspectorSheet> {
  late int _currentPage;
  bool _showPreview = true;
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
    final formattedText = SpatialPageTextFormatter.formatPageText(
      currentPageObj,
    );
    final snippet = widget.highlightSnippet?.trim();
    final showSnippet =
        snippet != null &&
        snippet.isNotEmpty &&
        _currentPage == widget.initialPage;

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
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Page Preview'),
                      selected: _showPreview,
                      onSelected: (_) => setState(() => _showPreview = true),
                    ),
                    ChoiceChip(
                      label: const Text('Extracted Text'),
                      selected: !_showPreview,
                      onSelected: (_) => setState(() => _showPreview = false),
                    ),
                  ],
                ),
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
            if (showSnippet) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: clinical.tonalCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Matched source text',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(snippet, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: clinical.tonalCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: _showPreview
                    ? _buildPreviewBody(theme)
                    : _buildTextBody(theme, formattedText),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewBody(ThemeData theme) {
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
        child: RawImage(image: image, fit: BoxFit.contain),
      ),
    );
  }

  Widget _buildTextBody(ThemeData theme, String formattedText) {
    if (formattedText.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No readable text extracted on this page.',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SelectableText(
        formattedText,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurface,
          fontFamily: 'monospace',
          height: 1.45,
        ),
      ),
    );
  }
}
