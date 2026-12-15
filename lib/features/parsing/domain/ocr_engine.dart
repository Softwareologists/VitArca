import 'dart:typed_data';

import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_engine.dart';
import 'package:vitarca/features/ingestion/domain/pdf_ingestion_service.dart';

abstract class OcrEngine {
  bool get isAvailable;

  Future<Result<String>> recognizeText(RenderedPagePreview pageImage);
}

class OcrDocumentEnricher {
  const OcrDocumentEnricher({required this.pdfEngine, required this.ocrEngine});

  final PdfEngine pdfEngine;
  final OcrEngine ocrEngine;

  Future<Result<IngestedPdfDocument>> enrichScannedPages({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
    int ocrDpi = 200,
  }) async {
    if (!ocrEngine.isAvailable || !document.hasScannedPages) {
      return Success(document);
    }

    final updatedPages = <IngestedPdfPage>[];
    for (final page in document.pages) {
      if (!page.isLikelyScanned) {
        updatedPages.add(page);
        continue;
      }

      final renderedResult = await pdfEngine.renderPage(
        pdfBytes,
        pageNumber: page.pageNumber,
        targetDpi: ocrDpi,
      );
      if (renderedResult is Failure<RenderedPagePreview>) {
        return Failure(renderedResult.error);
      }
      final rendered = (renderedResult as Success<RenderedPagePreview>).value;

      final ocrResult = await ocrEngine.recognizeText(rendered);
      if (ocrResult is Failure<String>) {
        return Failure(ocrResult.error);
      }
      final ocrText = (ocrResult as Success<String>).value.trim();
      final nonWhitespace = ocrText.replaceAll(RegExp(r'\s+'), '').length;

      updatedPages.add(
        IngestedPdfPage(
          pageNumber: page.pageNumber,
          width: page.width,
          height: page.height,
          fullText: ocrText.isNotEmpty ? ocrText : page.fullText,
          blocks: ocrText.isNotEmpty ? const [] : page.blocks,
          isLikelyScanned:
              nonWhitespace < PdfIngestionService.minDigitalTextCharsPerPage,
        ),
      );
    }

    return Success(
      IngestedPdfDocument(
        fileName: document.fileName,
        sha256: document.sha256,
        sizeBytes: document.sizeBytes,
        pages: updatedPages,
      ),
    );
  }
}
