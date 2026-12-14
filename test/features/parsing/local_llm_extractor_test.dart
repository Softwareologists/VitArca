import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/local_llm_extractor.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/parsing_pipeline.dart';

void main() {
  late MetricNormalizer normalizer;
  late LlmExtractionJsonParser jsonParser;

  const sampleDoc = IngestedPdfDocument(
    fileName: 'metabolic_report.pdf',
    sha256: 'hash-123',
    sizeBytes: 512,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: 'Quest Diagnostics\nFBS   105   mg/dL   70 - 99',
        blocks: [],
        isLikelyScanned: false,
      ),
    ],
  );

  setUp(() {
    normalizer = MetricNormalizer();
    jsonParser = LlmExtractionJsonParser(normalizer);
  });

  test(
    'maps clean structured LLM JSON into normalized ParsedReportDraft',
    () async {
      const runtime = _StubLocalLlmRuntime(
        isModelLoaded: true,
        output: Success('''
{
  "vendorName": "Quest Diagnostics",
  "reportTitle": "Comprehensive Metabolic Panel",
  "reportDate": "2026-10-14",
  "observations": [
    {
      "label": "FBS",
      "numericValue": 105,
      "unit": "mg/dl",
      "refLow": 70,
      "refHigh": 99,
      "sourcePage": 1,
      "confidence": 0.94
    }
  ]
}
'''),
      );

      final extractor = LocalLlmExtractor(
        runtime: runtime,
        jsonParser: jsonParser,
      );
      final result = await extractor.extract(sampleDoc);

      expect(result, isA<Success<ParsedReportDraft>>());
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.strategyUsed, equals(ExtractionStrategy.localLlm));
      expect(draft.vendorName, equals('Quest Diagnostics'));
      expect(draft.reportDate, equals(DateTime.utc(2026, 10, 14)));
      expect(draft.observations, hasLength(1));

      final obs = draft.observations.first;
      expect(obs.canonicalCode, equals('2345-7'));
      expect(obs.unit, equals('mg/dL'));
      expect(obs.numericValue, equals(105));
    },
  );

  test('recovers markdown-fenced JSON with prose, string numbers, and malformed rows', () async {
    const runtime = _StubLocalLlmRuntime(
      isModelLoaded: true,
      output: Success('''
Here is the extracted lab report:
```json
{
  "vendorName": "LabCorp",
  "reportTitle": "CBC & Thyroid",
  "observations": [
    {
      "label": "Hemoglobin",
      "numericValue": "14.2",
      "unit": "g/dl",
      "refLow": "12.0",
      "refHigh": 17.5
    },
    "corrupt-row-should-be-skipped",
    {
      "label": "Urine Ketones",
      "textValue": "Negative"
    },
  ]
}
```
Let me know if you need anything else.
'''),
    );

    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    );
    final result = await extractor.extract(sampleDoc);

    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].canonicalCode, equals('718-7'));
    expect(draft.observations[0].numericValue, equals(14.2));
    expect(draft.observations[0].unit, equals('g/dL'));
    expect(draft.observations[1].textValue, equals('Negative'));
    expect(draft.warnings, isNotEmpty);
  });

  test('returns ParsingFailure on unrecoverable garbage and falls back in pipeline when no model is installed', () async {
    final brokenExtractor = LocalLlmExtractor(
      runtime: const _StubLocalLlmRuntime(
        isModelLoaded: true,
        output: Success('Sorry, I cannot parse that PDF.'),
      ),
      jsonParser: jsonParser,
    );
    final failed = await brokenExtractor.extract(sampleDoc);
    expect(failed, isA<Failure<ParsedReportDraft>>());
    expect((failed as Failure<ParsedReportDraft>).error, isA<ParsingFailure>());

    final unloadedExtractor = LocalLlmExtractor(
      runtime: const _StubLocalLlmRuntime(
        isModelLoaded: false,
        output: Failure(PlatformFailure('not loaded')),
      ),
      jsonParser: jsonParser,
    );
    final pipeline = ParsingPipeline(
      extractors: [unloadedExtractor, HeuristicReportExtractor(normalizer)],
    );

    final fallbackResult = await pipeline.extract(sampleDoc);
    expect(fallbackResult, isA<Success<ParsedReportDraft>>());
    final draft = (fallbackResult as Success<ParsedReportDraft>).value;
    expect(draft.strategyUsed, equals(ExtractionStrategy.heuristic));
    expect(draft.observations.first.canonicalCode, equals('2345-7'));
  });
}

class _StubLocalLlmRuntime implements LocalLlmRuntime {
  const _StubLocalLlmRuntime({
    required this.isModelLoaded,
    required this.output,
  });

  @override
  final bool isModelLoaded;
  final Result<String> output;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    return output;
  }
}
