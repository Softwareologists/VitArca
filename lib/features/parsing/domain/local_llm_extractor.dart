import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';

abstract class LocalLlmRuntime {
  bool get isModelLoaded;

  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  });
}

class LocalLlmExtractor implements ReportExtractor {
  const LocalLlmExtractor({required this.runtime, required this.jsonParser});

  final LocalLlmRuntime runtime;
  final LlmExtractionJsonParser jsonParser;

  @override
  String get extractorId => 'local_llm';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.localLlm;

  @override
  bool get isAvailable => runtime.isModelLoaded;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    final generated = await runtime.generateStructuredJson(
      systemPrompt: LlmExtractionJsonParser.systemPrompt,
      userPrompt: LlmExtractionJsonParser.buildUserPrompt(document),
      jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
    );
    return generated.when(
      success: (rawOutput) => jsonParser.parseResponse(
        rawOutput: rawOutput,
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: document.fileName,
      ),
      failure: Failure.new,
    );
  }
}
