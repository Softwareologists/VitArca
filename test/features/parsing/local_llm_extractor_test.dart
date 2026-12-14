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

  test('extracts multi-page reports one page at a time and merges observations with sourcePage', () async {
    const multiPageDoc = IngestedPdfDocument(
      fileName: 'multipage_panel.pdf',
      sha256: 'hash-multi',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'LabCorp\nHemoglobin 13.5 g/dL 12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose 92 mg/dL 70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final runtime = _RecordingLocalLlmRuntime([
      const Success('''
{
  "vendorName": "LabCorp",
  "reportTitle": "CBC & Metabolic Panel",
  "reportDate": "2026-10-14",
  "observations": [
    {
      "label": "Hemoglobin",
      "numericValue": 13.5,
      "unit": "g/dL",
      "refLow": 12.0,
      "refHigh": 15.5,
      "sourcePage": 1,
      "confidence": 0.90
    }
  ]
}
'''),
      const Success('''
{
  "vendorName": "Unknown Lab",
  "reportTitle": "multipage panel",
  "observations": [
    {
      "label": "Fasting Glucose",
      "numericValue": 92,
      "unit": "mg/dL",
      "refLow": 70,
      "refHigh": 99,
      "sourcePage": 1,
      "confidence": 0.80
    }
  ]
}
'''),
    ]);

    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    );
    final result = await extractor.extract(multiPageDoc);

    expect(runtime.recordedPrompts, hasLength(2));
    expect(runtime.recordedPrompts[0], contains('--- PAGE 1 ---'));
    expect(runtime.recordedPrompts[0], contains('Hemoglobin'));
    expect(runtime.recordedPrompts[0], isNot(contains('--- PAGE 2 ---')));
    expect(runtime.recordedPrompts[1], contains('--- PAGE 2 ---'));
    expect(runtime.recordedPrompts[1], contains('Glucose'));
    expect(runtime.recordedPrompts[1], isNot(contains('--- PAGE 1 ---')));

    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.vendorName, equals('LabCorp'));
    expect(draft.reportTitle, equals('CBC & Metabolic Panel'));
    expect(draft.reportDate, equals(DateTime.utc(2026, 10, 14)));
    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].sourcePage, equals(1));
    expect(draft.observations[1].sourcePage, equals(2));
    expect(draft.observations[0].id, isNot(equals(draft.observations[1].id)));
    expect(draft.overallConfidence, closeTo(0.85, 0.001));
  });

  test(
    'continues past cover/blank pages and rejects empty documents cleanly',
    () async {
      const coverAndResultsDoc = IngestedPdfDocument(
        fileName: 'cover_plus_results.pdf',
        sha256: 'hash-cover',
        sizeBytes: 1024,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Patient Cover Letter: Welcome to our clinic.',
            blocks: [],
            isLikelyScanned: false,
          ),
          IngestedPdfPage(
            pageNumber: 2,
            width: 595,
            height: 842,
            fullText: '   ',
            blocks: [],
            isLikelyScanned: false,
          ),
          IngestedPdfPage(
            pageNumber: 3,
            width: 595,
            height: 842,
            fullText: 'TSH 2.4 mIU/L 0.4 - 4.0',
            blocks: [],
            isLikelyScanned: false,
          ),
        ],
      );

      final runtime = _RecordingLocalLlmRuntime([
        const Success(
          '{"vendorName":"Clinic","reportTitle":"Cover","observations":[]}',
        ),
        const Success('''
{
  "vendorName": "City Clinic",
  "reportTitle": "Thyroid Panel",
  "observations": [
    {
      "label": "TSH",
      "numericValue": 2.4,
      "unit": "mIU/L",
      "refLow": 0.4,
      "refHigh": 4.0
    }
  ]
}
'''),
      ]);

      final extractor = LocalLlmExtractor(
        runtime: runtime,
        jsonParser: jsonParser,
      );
      final result = await extractor.extract(coverAndResultsDoc);

      expect(runtime.recordedPrompts, hasLength(2));
      expect(result, isA<Success<ParsedReportDraft>>());
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.observations, hasLength(1));
      expect(draft.observations.first.sourcePage, equals(3));
      expect(draft.warnings, hasLength(2));

      const emptyDoc = IngestedPdfDocument(
        fileName: 'empty.pdf',
        sha256: 'hash-empty',
        sizeBytes: 0,
        pages: [],
      );
      final emptyResult = await extractor.extract(emptyDoc);
      expect(emptyResult, isA<Failure<ParsedReportDraft>>());
      expect(
        (emptyResult as Failure<ParsedReportDraft>).error,
        isA<ParsingFailure>(),
      );
    },
  );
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

class _RecordingLocalLlmRuntime implements LocalLlmRuntime {
  _RecordingLocalLlmRuntime(this._responses);

  final List<Result<String>> _responses;
  final List<String> recordedPrompts = [];
  var _index = 0;

  @override
  bool get isModelLoaded => true;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    recordedPrompts.add(userPrompt);
    final response = _responses[_index];
    _index++;
    return response;
  }
}
