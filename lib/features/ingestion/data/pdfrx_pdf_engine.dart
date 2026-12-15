import 'dart:typed_data';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_engine.dart';
import 'package:vitarca/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:pdfrx/pdfrx.dart';

class PdfrxPdfEngine implements PdfEngine {
  @override
  Future<Result<List<IngestedPdfPage>>> extractPages(Uint8List pdfBytes) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(pdfBytes);

      final pages = <IngestedPdfPage>[];
      for (final page in document.pages) {
        final structured = await page.loadStructuredText();
        final fullText = structured.fullText;
        final blocks = <PdfTextBlock>[];
        for (final fragment in structured.fragments) {
          final text = fragment.text.trim();
          if (text.isEmpty) continue;
          // PDFium uses bottom-left origin on some pages (top > bottom); normalize to top-down.
          final isBottomUp = fragment.bounds.top > fragment.bounds.bottom;
          final top = isBottomUp
              ? page.height - fragment.bounds.top
              : fragment.bounds.top;
          final bottom = isBottomUp
              ? page.height - fragment.bounds.bottom
              : fragment.bounds.bottom;
          blocks.add(
            PdfTextBlock(
              text: text,
              left: fragment.bounds.left,
              top: top,
              right: fragment.bounds.right,
              bottom: bottom,
            ),
          );
        }

        final nonWhitespace = fullText.replaceAll(RegExp(r'\s+'), '').length;
        pages.add(
          IngestedPdfPage(
            pageNumber: page.pageNumber,
            width: page.width,
            height: page.height,
            fullText: fullText,
            blocks: blocks,
            isLikelyScanned:
                nonWhitespace < PdfIngestionService.minDigitalTextCharsPerPage,
          ),
        );
      }
      return Success(pages);
    } catch (error) {
      return Failure(
        ParsingFailure('Failed to extract PDF text: $error', cause: error),
      );
    } finally {
      await document?.dispose();
    }
  }

  @override
  Future<Result<RenderedPagePreview>> renderPage(
    Uint8List pdfBytes, {
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(pdfBytes);

      if (pageNumber < 1 || pageNumber > document.pages.length) {
        return Failure(
          ValidationFailure(
            'Page $pageNumber out of bounds (1..${document.pages.length}).',
          ),
        );
      }

      final page = document.pages[pageNumber - 1];
      final targetWidth = (page.width * targetDpi / 72.0).round();
      final targetHeight = (page.height * targetDpi / 72.0).round();

      final image = await page.render(
        fullWidth: targetWidth.toDouble(),
        fullHeight: targetHeight.toDouble(),
      );
      if (image == null) {
        return Failure(
          ParsingFailure('Failed to render PDF page $pageNumber.'),
        );
      }

      try {
        final bgra = image.pixels;
        final rgba = Uint8List(bgra.length);
        for (var i = 0; i + 3 < bgra.length; i += 4) {
          rgba[i] = bgra[i + 2];
          rgba[i + 1] = bgra[i + 1];
          rgba[i + 2] = bgra[i];
          rgba[i + 3] = bgra[i + 3];
        }
        return Success(
          RenderedPagePreview(
            pageNumber: pageNumber,
            width: image.width,
            height: image.height,
            rgbaBytes: rgba,
          ),
        );
      } finally {
        image.dispose();
      }
    } catch (error) {
      return Failure(
        ParsingFailure(
          'Failed to render PDF page $pageNumber: $error',
          cause: error,
        ),
      );
    } finally {
      await document?.dispose();
    }
  }
}
