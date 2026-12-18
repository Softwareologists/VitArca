import 'dart:typed_data';

import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';

abstract class PdfEngine {
  Future<Result<List<IngestedPdfPage>>> extractPages(Uint8List pdfBytes);

  Future<Result<RenderedPagePreview>> renderPage(
    Uint8List pdfBytes, {
    required int pageNumber,
    int targetDpi = 150,
  });
}
