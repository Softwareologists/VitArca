import 'package:open_health/core/errors/app_failure.dart';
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
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final fallbackTitle = LlmExtractionJsonParser.defaultTitleFromFileName(
      document.fileName,
    );
    final mergedObservations = <ExtractedObservationDraft>[];
    final warnings = <String>[];
    String? vendorName;
    String? reportTitle;
    DateTime? reportDate;
    AppFailure? lastFailure;

    for (final page in document.pages) {
      final pageText = LlmExtractionJsonParser.extractPageText(page);
      if (pageText.isEmpty) {
        warnings.add('Skipped page ${page.pageNumber} with no readable text.');
        continue;
      }

      final generated = await runtime.generateStructuredJson(
        systemPrompt: LlmExtractionJsonParser.systemPrompt,
        userPrompt: LlmExtractionJsonParser.buildPagePrompt(document, page),
        jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
      );

      if (generated is Failure<String>) {
        lastFailure = generated.error;
        warnings.add(
          'Page ${page.pageNumber} inference failed: ${generated.error.message}',
        );
        continue;
      }

      final rawOutput = (generated as Success<String>).value;
      final parsed = jsonParser.parseResponse(
        rawOutput: rawOutput,
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: document.fileName,
        defaultPage: page.pageNumber,
        forceDefaultPage: true,
        observationIdOffset: mergedObservations.length,
      );

      parsed.when(
        success: (pageDraft) {
          mergedObservations.addAll(pageDraft.observations);
          warnings.addAll(pageDraft.warnings);
          if (vendorName == null && pageDraft.vendorName != 'Unknown Lab') {
            vendorName = pageDraft.vendorName;
          }
          if (reportTitle == null && pageDraft.reportTitle != fallbackTitle) {
            reportTitle = pageDraft.reportTitle;
          }
          reportDate ??= pageDraft.reportDate;
        },
        failure: (error) {
          lastFailure = error;
          warnings.add(
            'Page ${page.pageNumber} produced no usable observations: ${error.message}',
          );
        },
      );
    }

    if (mergedObservations.isEmpty) {
      return Failure(
        lastFailure ??
            const ParsingFailure(
              'Local LLM extracted zero valid observations across all pages.',
            ),
      );
    }

    final avgConfidence =
        mergedObservations.fold<double>(0, (sum, o) => sum + o.confidence) /
        mergedObservations.length;

    return Success(
      ParsedReportDraft(
        reportTitle: reportTitle ?? fallbackTitle,
        vendorName: vendorName ?? 'Unknown Lab',
        reportDate: reportDate,
        observations: mergedObservations,
        strategyUsed: ExtractionStrategy.localLlm,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: warnings,
      ),
    );
  }
}
