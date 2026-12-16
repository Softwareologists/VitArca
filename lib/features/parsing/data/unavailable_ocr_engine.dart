import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';

class UnavailableOcrEngine implements OcrEngine {
  const UnavailableOcrEngine();

  @override
  bool get isAvailable => false;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    return const Failure(
      PlatformFailure('This build does not include text recognition.'),
    );
  }
}
