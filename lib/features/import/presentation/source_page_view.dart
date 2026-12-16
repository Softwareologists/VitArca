import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/core/widgets/pdf_page_preview.dart';
import 'package:vitarca/features/import/domain/source_highlight_locator.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';

/// Renders one page of an imported PDF with paging controls, pinch zoom and a
/// highlight over the row that produced an entry.
///
/// The highlight is drawn only on [initialPage]. The parent must give this
/// widget a bounded height. When that height is small, only the page image is
/// shown.
class SourcePageView extends StatefulWidget {
  const SourcePageView({
    super.key,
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
  State<SourcePageView> createState() => _SourcePageViewState();
}

class _SourcePageViewState extends State<SourcePageView> {
  /// Below this height the highlight chip and page controls are hidden so the
  /// page image keeps the space, for example when the keyboard is open.
  static const double _minHeightForControls = 160;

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

    final image = await decodeRgbaPreview(
      rgbaBytes: preview.rgbaBytes,
      width: preview.width,
      height: preview.height,
    );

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

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (constraints.maxHeight >= _minHeightForControls) ...[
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
                PdfPagePaginationControls(
                  currentPage: _currentPage,
                  pageCount: pageCount,
                  onGoToPage: _goToPage,
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: clinical.tonalCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: PdfPageImageViewport(
                isLoading: _loadingImage,
                errorMessage: _imageError,
                image: _decodedImage,
                overlayBuilder: highlightBox == null
                    ? null
                    : (context, constraints) => Positioned(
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
