import 'dart:math';
import 'dart:typed_data';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/core/normalization/section_classifier.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/domain/metric_match_ai.dart';
import 'package:vitarca/features/import/domain/section_annotator.dart';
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
    this.knowledgeBase,
    this.matchAdvisor,
  });

  final PdfIngestionService pdfIngestionService;
  final ParsingPipeline parsingPipeline;
  final DraftToFhirMapper draftToFhirMapper;
  final LayoutTemplateLearner layoutTemplateLearner;
  final PdfRetentionSettingsRepository retentionSettingsRepository;
  final MetricNormalizer metricNormalizer;
  final OcrDocumentEnricher? ocrDocumentEnricher;
  final Future<LoincKnowledgeBase> Function()? knowledgeBase;
  final MetricMatchAiAdvisor? matchAdvisor;

  static const specimenUnclearReason = 'Specimen unclear';

  static const rememberedRangeReason = 'Range from your earlier entry';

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
    final rawDraft = await layoutTemplateLearner.applyRememberedRanges(
      document: effectiveDocument,
      draft: (extracted as Success<ParsedReportDraft>).value,
      reason: rememberedRangeReason,
    );
    final kb = await _loadKnowledgeBase();
    final sectionedDraft = _applySections(rawDraft, effectiveDocument, kb);
    final matchedDraft = await _applyMatching(sectionedDraft, kb);
    final auditedDraft = _auditDraftUnits(matchedDraft);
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

  /// Gives every row the specimen of its printed section and re-resolves rows
  /// whose catalog metric belongs to another specimen. In a report that mixes
  /// specimens, a row outside any section whose name LOINC knows for several
  /// specimens is flagged for review.
  ParsedReportDraft _applySections(
    ParsedReportDraft draft,
    IngestedPdfDocument document,
    LoincKnowledgeBase? knowledgeBase,
  ) {
    const classifier = SectionClassifier();
    final annotated = annotateSections(draft, document, classifier: classifier);
    final rows = [
      for (final obs in annotated.observations)
        obs.copyWith(
          specimen:
              classifier.classify(obs.sectionHeading)?.specimen ?? obs.specimen,
        ),
    ];
    final mixesSpecimens = rows.any(
      (obs) =>
          obs.specimen != Specimen.blood && obs.specimen != Specimen.unknown,
    );
    final kb = mixesSpecimens ? knowledgeBase : null;

    final updated = <ExtractedObservationDraft>[];
    for (final obs in rows) {
      var row = obs;
      final code = obs.canonicalCode;
      final current = code == null
          ? null
          : metricNormalizer.definitionForCode(code);
      final needsResolve =
          code == null ||
          (current != null &&
              !MetricNormalizer.matchesSpecimen(current, obs.specimen));
      if (needsResolve) {
        final resolved = metricNormalizer.resolveMetric(
          obs.rawLabel,
          specimen: obs.specimen,
        );
        row = resolved == null
            ? row.copyWith(clearCanonicalCode: true, clearCanonicalName: true)
            : row.copyWith(
                canonicalCode: resolved.loincCode,
                canonicalName: resolved.canonicalName,
              );
      }
      if (kb != null &&
          row.specimen == Specimen.unknown &&
          !row.reviewReasons.contains(specimenUnclearReason)) {
        final specimens = {
          for (final term in kb.exactMatches(row.rawLabel)) term.specimen,
        }.where((s) => s != Specimen.other && s != Specimen.unknown);
        if (specimens.length >= 2) {
          row = row.copyWith(
            needsReview: true,
            reviewReasons: [...row.reviewReasons, specimenUnclearReason],
          );
        }
      }
      updated.add(row);
    }
    return annotated.copyWith(observations: updated);
  }

  /// Runs the matching tiers on every row: matches set the row's code,
  /// suggestions wait for the user, and rows with several suggestions or
  /// nothing matched are marked for the AI tier when a model is ready.
  Future<ParsedReportDraft> _applyMatching(
    ParsedReportDraft draft,
    LoincKnowledgeBase? kb,
  ) async {
    final resolver = await _resolver(kb);
    final advisor = matchAdvisor;
    final aiReady = advisor != null && await advisor.isAvailable();
    final updated = <ExtractedObservationDraft>[];
    for (final obs in draft.observations) {
      final isStatus = obs.numericValue == null;
      final outcome = resolver.resolve(
        label: obs.rawLabel,
        specimen: obs.specimen,
        unit: obs.unit,
        isStatus: isStatus,
      );
      final unclearSpecimen = obs.reviewReasons.contains(specimenUnclearReason);
      updated.add(switch (outcome) {
        AutoMatchedOutcome(:final candidates) when unclearSpecimen =>
          obs.copyWith(
            matchSuggestions: candidates,
            matchPending: aiReady && candidates.length > 1,
          ),
        MatchedOutcome(:final candidate) => obs.copyWith(
          canonicalCode: candidate.code,
          canonicalName: candidate.name,
        ),
        AutoMatchedOutcome(:final candidates) => obs.copyWith(
          canonicalCode: candidates.first.code,
          canonicalName: candidates.first.name,
          automaticMatch: candidates,
        ),
        SuggestedOutcome(:final candidates) => obs.copyWith(
          matchSuggestions: candidates,
          matchPending: aiReady && candidates.length > 1,
        ),
        NoMatchOutcome(keptSeparate: true) => obs.copyWith(
          clearCanonicalCode: true,
          clearCanonicalName: true,
        ),
        NoMatchOutcome() =>
          aiReady &&
                  obs.canonicalCode == null &&
                  resolver
                      .aiCandidates(
                        label: obs.rawLabel,
                        specimen: obs.specimen,
                        unit: obs.unit,
                        isStatus: isStatus,
                      )
                      .isNotEmpty
              ? obs.copyWith(matchPending: true)
              : obs,
      });
    }
    return draft.copyWith(observations: updated);
  }

  /// Asks the AI tier to rank the candidates of the rows marked pending in
  /// [draft]. Every pending row id is in the result, mapped to its chips in
  /// the AI's order, or to an empty list when the AI gave no answer.
  ///
  /// A row with suggestions gets the AI's picks followed by the rest of its
  /// tier's candidates in resolver order. A row nothing matched gets only the
  /// AI's picks. Both are capped at [MetricResolver.maxSuggestions].
  Future<Map<String, List<MatchCandidate>>> suggestMatchesWithAi(
    ParsedReportDraft draft,
  ) async {
    final pending = [
      for (final obs in draft.observations)
        if (obs.matchPending) obs,
    ];
    if (pending.isEmpty) return const {};
    final advisor = matchAdvisor;
    final pools = <String, List<MatchCandidate>>{};
    var answers = const <String, List<MatchCandidate>>{};
    if (advisor != null) {
      final resolver = await _resolver(await _loadKnowledgeBase());
      final queries = <AiMatchQuery>[];
      for (final obs in pending) {
        final isStatus = obs.numericValue == null;
        final outcome = resolver.resolve(
          label: obs.rawLabel,
          specimen: obs.specimen,
          unit: obs.unit,
          isStatus: isStatus,
        );
        final candidates = switch (outcome) {
          SuggestedOutcome(:final pool) ||
          AutoMatchedOutcome(:final pool) => pools[obs.id] = pool,
          NoMatchOutcome(keptSeparate: false) => resolver.aiCandidates(
            label: obs.rawLabel,
            specimen: obs.specimen,
            unit: obs.unit,
            isStatus: isStatus,
          ),
          _ => const <MatchCandidate>[],
        };
        queries.add(
          AiMatchQuery(
            rowId: obs.id,
            label: obs.rawLabel,
            specimen: obs.specimen,
            unit: obs.unit,
            candidates: candidates,
          ),
        );
      }
      answers = await advisor.rank(queries);
    }
    return {
      for (final obs in pending)
        obs.id: _chips(answers[obs.id] ?? const [], pools[obs.id]),
    };
  }

  static List<MatchCandidate> _chips(
    List<MatchCandidate> ranked,
    List<MatchCandidate>? pool,
  ) {
    if (ranked.isEmpty) return const [];
    final picked = {for (final c in ranked) c.code};
    return [
      ...ranked,
      for (final c in pool ?? const <MatchCandidate>[])
        if (!picked.contains(c.code)) c,
    ].take(MetricResolver.maxSuggestions).toList();
  }

  Future<MetricResolver> _resolver(LoincKnowledgeBase? kb) async {
    return MetricResolver(normalizer: metricNormalizer, knowledgeBase: kb);
  }

  Future<LoincKnowledgeBase?> _loadKnowledgeBase() async {
    final load = knowledgeBase;
    if (load == null) return null;
    try {
      return await load();
    } on Object {
      return null;
    }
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
          metricNormalizer.resolveMetric(obs.rawLabel, specimen: obs.specimen);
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

      if (!def.supportedUnits.contains(UnitNormalizer.canonicalize(rawUnit))) {
        final reasons = List<String>.from(obs.reviewReasons);
        final reason = def.isPossible((conversion as Success<double>).value)
            ? 'Unusual unit "$rawUnit" for ${def.canonicalName} — check the value'
            : 'Unusual unit "$rawUnit" for ${def.canonicalName} gives an '
                  'impossible value — won\'t plot until the unit is fixed';
        if (!reasons.contains(reason)) reasons.add(reason);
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
    final sameLabel =
        existing != null && existing.rawLabel.trim() == input.rawLabel.trim();
    final edited = _normalizeObservationFields(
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
      sectionHeading: existing?.sectionHeading,
      specimen: existing?.specimen ?? Specimen.unknown,
      printedFlag:
          existing != null &&
              existing.numericValue == input.numericValue &&
              existing.textValue?.trim() == input.textValue?.trim()
          ? existing.printedFlag
          : null,
      matchedCode: sameLabel ? existing.canonicalCode : null,
      matchedName: sameLabel ? existing.canonicalName : null,
    );
    return sameLabel
        ? edited.copyWith(
            matchSuggestions: existing.matchSuggestions,
            automaticMatch: existing.automaticMatch,
            aiRanked: existing.aiRanked,
          )
        : edited;
  }

  /// The draft a layout template learns from: codes that a saved test name
  /// match or an automatic match supplies are left out, so removing the match also stops future
  /// reports from that lab joining it.
  ParsedReportDraft _withoutRuleCodes(ParsedReportDraft draft) {
    return draft.copyWith(
      observations: [
        for (final obs in draft.observations)
          _ruleSuppliesCode(obs) || _isAutomatic(obs)
              ? obs.copyWith(clearCanonicalCode: true, clearCanonicalName: true)
              : obs,
      ],
    );
  }

  bool _isAutomatic(ExtractedObservationDraft obs) =>
      obs.automaticMatch.isNotEmpty &&
      obs.automaticMatch.first.code == obs.canonicalCode;

  bool _ruleSuppliesCode(ExtractedObservationDraft obs) {
    final rule = metricNormalizer.matchRules.lookup(obs.rawLabel, obs.specimen);
    return rule?.decision == MatchDecision.accept &&
        rule?.targetCode == obs.canonicalCode;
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
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
    String? printedFlag,
    String? matchedCode,
    String? matchedName,
  }) {
    final trimmedLabel = rawLabel.trim();
    final resolved = metricNormalizer.resolveMetric(
      trimmedLabel,
      specimen: specimen,
    );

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
      canonicalCode: matchedCode ?? resolved?.loincCode,
      canonicalName: matchedCode != null
          ? matchedName
          : resolved?.canonicalName,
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
      sectionHeading: sectionHeading,
      specimen: specimen,
      printedFlag: printedFlag,
    );
  }

  ObservationInterpretation? evaluateObservationInterpretation(
    ExtractedObservationDraft obs,
  ) {
    final interpretation = draftToFhirMapper.interpretDraft(obs);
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
          sectionHeading: obs.sectionHeading,
          specimen: obs.specimen,
          printedFlag: obs.printedFlag,
          matchedCode: obs.canonicalCode,
          matchedName: obs.canonicalName,
        ).copyWith(automaticMatch: obs.automaticMatch),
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
        confirmedDraft: _withoutRuleCodes(normalizedDraft),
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
