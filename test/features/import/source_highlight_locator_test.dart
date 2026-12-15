import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/features/import/domain/source_highlight_locator.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';

void main() {
  test('locates normalized row box by snippet and falls back to label', () {
    const page = IngestedPdfPage(
      pageNumber: 1,
      width: 600,
      height: 800,
      fullText: 'Fasting Glucose 94 mg/dL\nHemoglobin 14.2 g/dL',
      blocks: [
        PdfTextBlock(
          text: 'Fasting Glucose',
          left: 40,
          top: 120,
          right: 180,
          bottom: 136,
        ),
        PdfTextBlock(
          text: '94 mg/dL',
          left: 240,
          top: 120,
          right: 320,
          bottom: 136,
        ),
        PdfTextBlock(
          text: 'Hemoglobin',
          left: 40,
          top: 160,
          right: 140,
          bottom: 176,
        ),
        PdfTextBlock(
          text: '14.2 g/dL',
          left: 240,
          top: 160,
          right: 320,
          bottom: 176,
        ),
      ],
      isLikelyScanned: false,
    );

    final bySnippet = SourceHighlightLocator.locateHighlight(
      page: page,
      snippet: 'Fasting Glucose | 94 | mg/dL',
      label: 'Fasting Glucose',
    );
    expect(bySnippet, isNotNull);
    expect(bySnippet!.left, closeTo(36 / 600, 1e-4));
    expect(bySnippet.right, closeTo(324 / 600, 1e-4));
    expect(bySnippet.top, closeTo(118 / 800, 1e-4));
    expect(bySnippet.bottom, closeTo(138 / 800, 1e-4));

    final byLabelOnly = SourceHighlightLocator.locateHighlight(
      page: page,
      label: 'Hemoglobin',
    );
    expect(byLabelOnly, isNotNull);
    expect(byLabelOnly!.top, closeTo(158 / 800, 1e-4));
    expect(byLabelOnly.bottom, closeTo(178 / 800, 1e-4));
  });

  test('normalizes bottom-up PDF block coordinates and returns null when unmatched or empty', () {
    const bottomUpPage = IngestedPdfPage(
      pageNumber: 1,
      width: 600,
      height: 800,
      fullText: 'TSH 2.4 mIU/L',
      blocks: [
        PdfTextBlock(text: 'TSH', left: 50, top: 700, right: 100, bottom: 684),
        PdfTextBlock(
          text: '2.4 mIU/L',
          left: 200,
          top: 700,
          right: 280,
          bottom: 684,
        ),
      ],
      isLikelyScanned: false,
    );

    final box = SourceHighlightLocator.locateHighlight(
      page: bottomUpPage,
      label: 'TSH',
    );
    expect(box, isNotNull);
    expect(box!.top, closeTo(98 / 800, 1e-4));
    expect(box.bottom, closeTo(118 / 800, 1e-4));

    expect(
      SourceHighlightLocator.locateHighlight(
        page: bottomUpPage,
        label: 'Unrelated Biomarker',
      ),
      isNull,
    );

    const emptyPage = IngestedPdfPage(
      pageNumber: 1,
      width: 600,
      height: 800,
      fullText: '',
      blocks: [],
      isLikelyScanned: true,
    );
    expect(
      SourceHighlightLocator.locateHighlight(page: emptyPage, label: 'TSH'),
      isNull,
    );
  });
}
