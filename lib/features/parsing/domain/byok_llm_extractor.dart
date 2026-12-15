import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/byok_config_service.dart';
import 'package:open_health/features/parsing/domain/byok_models.dart';
import 'package:open_health/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

class ByokLlmExtractor implements ReportExtractor {
  const ByokLlmExtractor({
    required this.client,
    required this.settingsRepository,
    required this.jsonParser,
    this.hybridAuditor,
  });

  final ByokLlmClient client;
  final ByokSettingsRepository settingsRepository;
  final LlmExtractionJsonParser jsonParser;
  final ExtractionHybridAuditor? hybridAuditor;

  @override
  String get extractorId => 'byok_llm';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.byokLlm;

  @override
  bool get isAvailable => settingsRepository.isReadyForExtraction;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final configResult = await settingsRepository.loadConfig();
    if (configResult is Failure<ByokConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<ByokConfig>).value;

    if (!config.isEnabled || !config.privacyConsentAccepted) {
      return const Failure(
        ValidationFailure(
          'BYOK extraction is disabled or missing privacy opt-in consent.',
        ),
      );
    }

    final apiKeyResult = await settingsRepository.readApiKey(config.provider);
    if (apiKeyResult is Failure<String?>) {
      return Failure(apiKeyResult.error);
    }
    final apiKey = (apiKeyResult as Success<String?>).value;

    final validationError = ByokConfigService.validateConfig(
      config,
      apiKey: apiKey,
      requireEnabled: true,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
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

      var pageObservations = <ExtractedObservationDraft>[];
      var singlePassUsable = false;

      final generated = await client.generateStructuredJson(
        config: config,
        apiKey: apiKey,
        systemPrompt: LlmExtractionJsonParser.systemPrompt,
        userPrompt: LlmExtractionJsonParser.buildPagePrompt(document, page),
        jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
      );

      if (generated is Failure<String>) {
        if (_isFatalTransportOrAuthFailure(generated.error)) {
          return Failure(generated.error);
        }
        lastFailure = generated.error;
        warnings.add(
          'Page ${page.pageNumber} inference failed: ${generated.error.message}',
        );
      } else {
        final rawOutput = (generated as Success<String>).value;
        final parsed = jsonParser.parseResponse(
          rawOutput: rawOutput,
          strategy: ExtractionStrategy.byokLlm,
          fallbackFileName: document.fileName,
          defaultPage: page.pageNumber,
          forceDefaultPage: true,
          observationIdOffset: mergedObservations.length,
        );

        parsed.when(
          success: (pageDraft) {
            singlePassUsable = true;
            pageObservations = pageDraft.observations;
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

      final repetitionDetected =
          singlePassUsable &&
          ExtractionHybridAuditor.isRepetitionLoop(
            page,
            pageObservations.length,
          );
      if (!singlePassUsable || repetitionDetected) {
        final chunks = SpatialPageTextFormatter.splitPageIntoStickyChunks(
          pageText,
        );
        if (chunks.length > 1) {
          final chunkObservations = <ExtractedObservationDraft>[];
          for (var i = 0; i < chunks.length; i++) {
            final chunkGenerated = await client.generateStructuredJson(
              config: config,
              apiKey: apiKey,
              systemPrompt: LlmExtractionJsonParser.systemPrompt,
              userPrompt: LlmExtractionJsonParser.buildChunkPrompt(
                document,
                page,
                chunkText: chunks[i],
                chunkIndex: i + 1,
                totalChunks: chunks.length,
              ),
              jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
            );
            if (chunkGenerated is Failure<String>) {
              if (_isFatalTransportOrAuthFailure(chunkGenerated.error)) {
                return Failure(chunkGenerated.error);
              }
              warnings.add(
                'Page ${page.pageNumber} chunk ${i + 1} failed: ${chunkGenerated.error.message}',
              );
              continue;
            }
            final chunkParsed = jsonParser.parseResponse(
              rawOutput: (chunkGenerated as Success<String>).value,
              strategy: ExtractionStrategy.byokLlm,
              fallbackFileName: document.fileName,
              defaultPage: page.pageNumber,
              forceDefaultPage: true,
              observationIdOffset:
                  mergedObservations.length + chunkObservations.length,
            );
            chunkParsed.when(
              success: (chunkDraft) {
                chunkObservations.addAll(chunkDraft.observations);
                warnings.addAll(chunkDraft.warnings);
                if (vendorName == null &&
                    chunkDraft.vendorName != 'Unknown Lab') {
                  vendorName = chunkDraft.vendorName;
                }
                if (reportTitle == null &&
                    chunkDraft.reportTitle != fallbackTitle) {
                  reportTitle = chunkDraft.reportTitle;
                }
                reportDate ??= chunkDraft.reportDate;
              },
              failure: (error) {
                warnings.add(
                  'Page ${page.pageNumber} chunk ${i + 1} produced no usable observations: ${error.message}',
                );
              },
            );
          }

          if (chunkObservations.isNotEmpty) {
            final deduped = hybridAuditor != null
                ? hybridAuditor!.deduplicateObservations(chunkObservations)
                : ExtractionHybridAuditor.deduplicateList(chunkObservations);
            pageObservations = deduped;
          }
        }
      }

      if (hybridAuditor != null) {
        final mergeResult = hybridAuditor!.mergeAndAuditPage(
          page: page,
          llmObservations: pageObservations,
          idOffset: mergedObservations.length,
        );
        mergedObservations.addAll(mergeResult.observations);
        warnings.addAll(mergeResult.warnings);
      } else {
        mergedObservations.addAll(pageObservations);
      }
    }

    if (mergedObservations.isEmpty) {
      return Failure(
        lastFailure ??
            const ParsingFailure(
              'BYOK LLM extracted zero valid observations across all pages.',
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
        strategyUsed: ExtractionStrategy.byokLlm,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: warnings,
      ),
    );
  }

  static bool _isFatalTransportOrAuthFailure(AppFailure failure) =>
      failure is AuthFailure ||
      failure is NetworkFailure ||
      failure is ValidationFailure;
}
