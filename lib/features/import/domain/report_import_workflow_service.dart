import 'dart:math';
import 'dart:typed_data';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_file_picker.dart';
import 'package:vitarca/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:vitarca/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:vitarca/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:vitarca/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:vitarca/features/parsing/domain/layout_template_learner.dart';
import 'package:vitarca/features/parsing/domain/layout_template_models.dart';
import 'package:vitarca/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';
import 'package:vitarca/features/parsing/domain/parsing_pipeline.dart';

class ReportImportWorkflowService {
  const ReportImportWorkflowService({
    required this.pdfIngestionService,
    required this.parsingPipeline,
    required this.draftToFhirMapper,
    required this.layoutTemplateLearner,
    required this.retentionSettingsRepository,
    required this.metricNormalizer,
    this.ocrDocumentEnricher,
  });

  final PdfIngestionService pdfIngestionService;
  final ParsingPipeline parsingPipeline;
  final DraftToFhirMapper draftToFhirMapper;
  final LayoutTemplateLearner layoutTemplateLearner;
  final PdfRetentionSettingsRepository retentionSettingsRepository;
  final MetricNormalizer metricNormalizer;
  final OcrDocumentEnricher? ocrDocumentEnricher;

  static const scannedPagesUnreadableWarning =
      "This version can't read scanned pages. Enter those results by hand.";

  bool get canReadScannedPages =>
      ocrDocumentEnricher?.ocrEngine.isAvailable ?? false;

  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async {
    final inspected = await pdfIngestionService.inspectPdf(
      pdfBytes: file.bytes,
      fileName: file.fileName,
    );
    if (inspected is Failure<IngestedPdfDocument>) {
      return Failure(inspected.error);
    }
    final document = (inspected as Success<IngestedPdfDocument>).value;

    final modeResult = await retentionSettingsRepository.getGlobalMode();
    if (modeResult is Failure<PdfRetentionMode>) {
      return Failure(modeResult.error);
    }
    final globalMode = (modeResult as Success<PdfRetentionMode>).value;
    final defaultRetain = PdfRetentionResolver.shouldRetain(
      globalMode: globalMode,
    );

    return Success((document: document, defaultRetainPdf: defaultRetain));
  }

  Future<Result<({IngestedPdfDocument document, ParsedReportDraft draft})>>
  runExtraction({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async {
    var effectiveDocument = document;
    final ocrWarnings = <String>[];

    final enricher = ocrDocumentEnricher;
    if (effectiveDocument.hasScannedPages && enricher != null) {
      final enriched = await enricher.enrichScannedPages(
        document: effectiveDocument,
        pdfBytes: pdfBytes,
      );
      if (enriched is Success<IngestedPdfDocument>) {
        effectiveDocument = enriched.value;
      } else if (enriched is Failure<IngestedPdfDocument>) {
        ocrWarnings.add(
          'Scanned page text recognition failed: ${enriched.error.message}',
        );
      }
    }

    final skipsScannedPages =
        effectiveDocument.hasScannedPages && !canReadScannedPages;

    final extracted = await parsingPipeline.extract(effectiveDocument);
    if (extracted is Failure<ParsedReportDraft>) {
      return Failure(
        skipsScannedPages
            ? const ParsingFailure(scannedPagesUnreadableWarning)
            : extracted.error,
      );
    }
    final rawDraft = (extracted as Success<ParsedReportDraft>).value;
    final auditedDraft = _auditDraftUnits(rawDraft);
    final extractorWarnings = skipsScannedPages
        ? auditedDraft.warnings
              .where((w) => w != scannedPagesIncompleteTextWarning)
              .toList()
        : auditedDraft.warnings;
    final leadingWarnings = [
      if (skipsScannedPages) scannedPagesUnreadableWarning,
      ...ocrWarnings,
    ];
    final draft = leadingWarnings.isEmpty
        ? auditedDraft
        : auditedDraft.copyWith(
            warnings: [...leadingWarnings, ...extractorWarnings],
          );

    return Success((document: effectiveDocument, draft: draft));
  }

  ParsedReportDraft _auditDraftUnits(ParsedReportDraft draft) {
    var changed = false;
    final updatedObservations = <ExtractedObservationDraft>[];

    for (final obs in draft.observations) {
      if (obs.numericValue == null) {
        updatedObservations.add(obs);
        continue;
      }

      final def =
          (obs.canonicalCode != null
              ? metricNormalizer.definitionForCode(obs.canonicalCode!)
              : null) ??
          metricNormalizer.resolveMetric(obs.rawLabel);
      if (def == null) {
        updatedObservations.add(obs);
        continue;
      }

      final rawUnit = obs.unit?.trim() ?? '';
      if (rawUnit.isEmpty) {
        final inferred = metricNormalizer.inferMissingUnit(
          definition: def,
          value: obs.numericValue!,
          refLow: obs.refLow,
          refHigh: obs.refHigh,
        );
        final reasons = List<String>.from(obs.reviewReasons);
        if (!inferred.ambiguous && inferred.inferredUnit != null) {
          final reason =
              'Unit inferred as ${inferred.inferredUnit} — please verify';
          if (!reasons.contains(reason)) {
            reasons.add(reason);
          }
          updatedObservations.add(
            obs.copyWith(
              unit: inferred.inferredUnit,
              needsReview: true,
              reviewReasons: reasons,
            ),
          );
          changed = true;
        } else {
          final hasMissingUnitReason = reasons.any(
            (r) => r.toLowerCase().contains('missing unit'),
          );
          if (!hasMissingUnitReason) {
            reasons.add(
              'Missing unit — choose ${inferred.candidateUnits.join(' or ')}',
            );
          }
          updatedObservations.add(
            obs.copyWith(
              clearUnit: true,
              needsReview: true,
              reviewReasons: reasons,
            ),
          );
          changed = true;
        }
        continue;
      }

      final conversion = metricNormalizer.convertValue(
        loincCode: def.loincCode,
        value: obs.numericValue!,
        fromUnit: rawUnit,
        toUnit: def.canonicalUnit,
      );
      if (conversion is Failure<double>) {
        final reasons = List<String>.from(obs.reviewReasons);
        final reason =
            'Unrecognized unit "$rawUnit" — won\'t plot on trend charts';
        if (!reasons.contains(reason)) {
          reasons.add(reason);
        }
        updatedObservations.add(
          obs.copyWith(needsReview: true, reviewReasons: reasons),
        );
        changed = true;
        continue;
      }

      updatedObservations.add(obs);
    }

    if (!changed) return draft;
    return draft.copyWith(observations: updatedObservations);
  }

  Future<Result<PreparedPdfImport>> extractFromPdf({
    required PickedPdfFile file,
  }) async {
    final inspectedResult = await inspectDocument(file);
    if (inspectedResult
        is Failure<({IngestedPdfDocument document, bool defaultRetainPdf})>) {
      return Failure(inspectedResult.error);
    }
    final inspected =
        (inspectedResult
                as Success<
                  ({IngestedPdfDocument document, bool defaultRetainPdf})
                >)
            .value;

    final extractedResult = await runExtraction(
      document: inspected.document,
      pdfBytes: file.bytes,
    );
    if (extractedResult
        is Failure<({IngestedPdfDocument document, ParsedReportDraft draft})>) {
      return Failure(extractedResult.error);
    }
    final extracted =
        (extractedResult
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;

    return Success(
      PreparedPdfImport(
        fileName: file.fileName,
        pdfBytes: file.bytes,
        document: extracted.document,
        initialDraft: extracted.draft,
        defaultRetainPdf: inspected.defaultRetainPdf,
      ),
    );
  }

  ParsedReportDraft createManualDraft(
    IngestedPdfDocument document, {
    List<String> warnings = const [],
  }) {
    return ParsedReportDraft(
      reportTitle: LlmExtractionJsonParser.defaultTitleFromFileName(
        document.fileName,
      ),
      vendorName: '',
      observations: const [],
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 1.0,
      warnings: warnings,
    );
  }

  ExtractedObservationDraft applyUserEdit({
    required ObservationEditInput input,
    ExtractedObservationDraft? existing,
    required String id,
  }) {
    return _normalizeObservationFields(
      id: id,
      rawLabel: input.rawLabel,
      numericValue: input.numericValue,
      textValue: input.textValue,
      unit: input.unit,
      refLow: input.refLow,
      refHigh: input.refHigh,
      rawReferenceText: input.rawReferenceText,
      confidence: 1.0,
      sourcePage: input.sourcePage < 1 ? 1 : input.sourcePage,
      sourceSnippet: existing?.sourceSnippet,
    );
  }

  ExtractedObservationDraft _normalizeObservationFields({
    required String id,
    required String rawLabel,
    required double? numericValue,
    required String? textValue,
    required String? unit,
    required double? refLow,
    required double? refHigh,
    required String? rawReferenceText,
    required double confidence,
    required int sourcePage,
    required String? sourceSnippet,
  }) {
    final trimmedLabel = rawLabel.trim();
    final resolved = metricNormalizer.resolveMetric(trimmedLabel);

    final trimmedUnit = unit?.trim();
    final canonicalUnit = trimmedUnit != null && trimmedUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(trimmedUnit)
        : null;

    final trimmedRefText = rawReferenceText?.trim();
    final normalizedRefText =
        trimmedRefText != null && trimmedRefText.isNotEmpty
        ? trimmedRefText
        : null;

    var resolvedLow = refLow;
    var resolvedHigh = refHigh;
    if (resolvedLow == null &&
        resolvedHigh == null &&
        normalizedRefText != null) {
      final parsedRange = LlmExtractionJsonParser.parseReferenceRange(
        normalizedRefText,
      );
      if (parsedRange != null) {
        resolvedLow = parsedRange.low;
        resolvedHigh = parsedRange.high;
      }
    }

    final trimmedText = textValue?.trim();
    final normalizedText =
        numericValue == null && trimmedText != null && trimmedText.isNotEmpty
        ? trimmedText
        : null;

    return ExtractedObservationDraft(
      id: id,
      rawLabel: trimmedLabel,
      canonicalCode: resolved?.loincCode,
      canonicalName: resolved?.canonicalName,
      numericValue: numericValue,
      textValue: normalizedText,
      unit: canonicalUnit,
      refLow: resolvedLow,
      refHigh: resolvedHigh,
      rawReferenceText: normalizedRefText,
      confidence: confidence,
      sourcePage: sourcePage,
      sourceSnippet: sourceSnippet,
      needsReview: false,
      reviewReasons: const [],
    );
  }

  ObservationInterpretation? evaluateObservationInterpretation(
    ExtractedObservationDraft obs,
  ) {
    if (obs.numericValue == null) return null;
    final interpretation = metricNormalizer.evaluateInterpretation(
      value: obs.numericValue!,
      refLow: obs.refLow,
      refHigh: obs.refHigh,
    );
    return interpretation == ObservationInterpretation.unknown
        ? null
        : interpretation;
  }

  Future<Result<RenderedPagePreview>> renderSourcePage({
    required Uint8List pdfBytes,
    required int pageNumber,
    int targetDpi = 150,
  }) {
    return pdfIngestionService.renderPreview(
      pdfBytes: pdfBytes,
      pageNumber: pageNumber,
      targetDpi: targetDpi,
    );
  }

  Future<Result<CommittedReportImport>> commitReviewedImport({
    required String patientId,
    required Uint8List pdfBytes,
    required IngestedPdfDocument document,
    required ParsedReportDraft reviewedDraft,
    required bool retainPdf,
    bool learnLayoutTemplate = true,
    String? reportId,
  }) async {
    if (patientId.trim().isEmpty) {
      return const Failure(
        ValidationFailure('Active profile is required before saving.'),
      );
    }

    final title = reviewedDraft.reportTitle.trim();
    if (title.isEmpty) {
      return const Failure(
        ValidationFailure('Please enter a report title before saving.'),
      );
    }

    if (reviewedDraft.observations.isEmpty) {
      return const Failure(
        ValidationFailure('Add at least one test result before saving.'),
      );
    }

    final normalizedObservations = <ExtractedObservationDraft>[];
    for (final obs in reviewedDraft.observations) {
      final label = obs.rawLabel.trim();
      if (label.isEmpty) {
        return const Failure(
          ValidationFailure('Every test result must have a name.'),
        );
      }
      if (!obs.hasValue) {
        return Failure(
          ValidationFailure(
            'Test result "$label" must have a numeric or text value.',
          ),
        );
      }

      normalizedObservations.add(
        _normalizeObservationFields(
          id: obs.id,
          rawLabel: label,
          numericValue: obs.numericValue,
          textValue: obs.textValue,
          unit: obs.unit,
          refLow: obs.refLow,
          refHigh: obs.refHigh,
          rawReferenceText: obs.rawReferenceText,
          confidence: obs.confidence,
          sourcePage: obs.sourcePage,
          sourceSnippet: obs.sourceSnippet,
        ),
      );
    }

    final vendor = reviewedDraft.vendorName.trim().isEmpty
        ? 'Lab Report'
        : reviewedDraft.vendorName.trim();

    final normalizedDraft = reviewedDraft.copyWith(
      reportTitle: title,
      vendorName: vendor,
      observations: normalizedObservations,
    );

    final resolvedReportId = (reportId != null && reportId.trim().isNotEmpty)
        ? reportId.trim()
        : _generateReportId();

    final mapped = draftToFhirMapper.map(
      draft: normalizedDraft,
      patientId: patientId,
      reportId: resolvedReportId,
    );

    final committed = await pdfIngestionService.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: mapped.report,
      observations: mapped.observations,
      retainPdfOverride: retainPdf,
    );
    if (committed is Failure<FhirDiagnosticReport>) {
      return Failure(committed.error);
    }
    final savedReport = (committed as Success<FhirDiagnosticReport>).value;

    var templateLearned = false;
    String? learnedVendorName;
    String? learningWarning;

    if (learnLayoutTemplate) {
      final learned = await layoutTemplateLearner.learnFromConfirmedDraft(
        document: document,
        confirmedDraft: normalizedDraft,
      );
      if (learned is Success<VendorLayoutTemplates>) {
        templateLearned = true;
        learnedVendorName = learned.value.vendorName;
      } else if (learned is Failure<VendorLayoutTemplates>) {
        learningWarning = learned.error.message;
      }
    }

    return Success(
      CommittedReportImport(
        report: savedReport,
        observationCount: mapped.observations.length,
        retainedPdf: savedReport.attachmentSha256 != null,
        templateLearned: templateLearned,
        learnedVendorName: learnedVendorName,
        templateLearningWarning: learningWarning,
      ),
    );
  }

  static String _generateReportId() {
    final micros = DateTime.now().toUtc().microsecondsSinceEpoch;
    final suffix = Random.secure()
        .nextInt(0x10000)
        .toRadixString(16)
        .padLeft(4, '0');
    return 'rep-$micros-$suffix';
  }
}
