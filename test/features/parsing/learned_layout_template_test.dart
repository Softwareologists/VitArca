import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/data/drift_layout_template_repository.dart';
import 'package:open_health/features/parsing/domain/layout_fingerprinter.dart';
import 'package:open_health/features/parsing/domain/layout_template_learner.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';
import 'package:open_health/features/parsing/domain/learned_template_extractor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/local_llm_extractor.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/parsing_pipeline.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftLayoutTemplateRepository repository;
  late LayoutFingerprinter fingerprinter;
  late LayoutTemplateLearner learner;
  late MetricNormalizer normalizer;
  late LearnedTemplateExtractor templateExtractor;
  late _CountingLocalLlmRuntime llmRuntime;
  late ParsingPipeline pipeline;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_tpl_test_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'templates.db')),
        passphrase: 'template-test-passphrase',
        runInBackground: false,
      ),
    );
    final payloadCodec = CompressedPayloadCodec(HostZstdCompressionCodec());
    repository = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    fingerprinter = const LayoutFingerprinter();
    learner = LayoutTemplateLearner(
      fingerprinter: fingerprinter,
      repository: repository,
    );
    normalizer = MetricNormalizer();
    templateExtractor = LearnedTemplateExtractor(
      fingerprinter: fingerprinter,
      repository: repository,
      normalizer: normalizer,
    );
    llmRuntime = _CountingLocalLlmRuntime();
    final llmExtractor = LocalLlmExtractor(
      runtime: llmRuntime,
      jsonParser: LlmExtractionJsonParser(normalizer),
    );
    pipeline = ParsingPipeline(extractors: [templateExtractor, llmExtractor]);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('learns non-standard column layout + custom alias, extracts next report with zero LLM calls, and increments confirmation count', () async {
    const report1 = IngestedPdfDocument(
      fileName: 'metro_panel_jan.pdf',
      sha256: 'hash-r1',
      sizeBytes: 1000,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Metro Diagnostics Lab
Patient: Alice Doe
Date: 2026-01-15
Analyte | Reference | Result | Unit
Hb-A | 12.0 - 15.5 | 13.8 | g/dL
FBS | 70 - 99 | 96 | mg/dL
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final confirmedDraft1 = ParsedReportDraft(
      reportTitle: 'Metabolic & CBC',
      vendorName: 'Metro Diagnostics Lab',
      reportDate: DateTime.utc(2026, 1, 15),
      strategyUsed: ExtractionStrategy.localLlm,
      overallConfidence: 0.94,
      observations: const [
        ExtractedObservationDraft(
          id: 'c1',
          rawLabel: 'Hb-A',
          canonicalCode: '718-7',
          canonicalName: 'Hemoglobin',
          numericValue: 13.8,
          unit: 'g/dL',
          refLow: 12.0,
          refHigh: 15.5,
          rawReferenceText: '12.0 - 15.5',
          confidence: 0.95,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: 'c2',
          rawLabel: 'FBS',
          canonicalCode: '2345-7',
          canonicalName: 'Glucose [Mass/volume] in Serum or Plasma',
          numericValue: 96,
          unit: 'mg/dL',
          refLow: 70,
          refHigh: 99,
          rawReferenceText: '70 - 99',
          confidence: 0.94,
          sourcePage: 1,
        ),
      ],
    );

    final learnResult = await learner.learnFromConfirmedDraft(
      document: report1,
      confirmedDraft: confirmedDraft1,
    );
    expect(learnResult, isA<Success<LearnedLayoutTemplate>>());
    final learned = (learnResult as Success<LearnedLayoutTemplate>).value;
    expect(learned.confirmedCount, equals(1));
    expect(learned.columnMapping.labelColumn, equals(0));
    expect(learned.columnMapping.referenceColumn, equals(1));
    expect(learned.columnMapping.valueColumn, equals(2));
    expect(learned.columnMapping.unitColumn, equals(3));

    const report2 = IngestedPdfDocument(
      fileName: 'metro_panel_mar.pdf',
      sha256: 'hash-r2',
      sizeBytes: 1050,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Metro Diagnostics Lab
Patient: Bob Smith
Date: 2026-03-20
Analyte | Reference | Result | Unit
Hb-A | 12.0 - 15.5 | 14.6 | g/dL
Creatinine | 0.6 - 1.3 | 0.95 | mg/dL
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final fastResult = await pipeline.extract(report2);
    expect(llmRuntime.callCount, equals(0));
    expect(fastResult, isA<Success<ParsedReportDraft>>());
    final draft2 = (fastResult as Success<ParsedReportDraft>).value;
    expect(draft2.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(draft2.vendorName, equals('Metro Diagnostics Lab'));
    expect(draft2.reportDate, equals(DateTime.utc(2026, 3, 20)));
    expect(draft2.observations, hasLength(2));

    final hb = draft2.observations.firstWhere((o) => o.rawLabel == 'Hb-A');
    expect(hb.canonicalCode, equals('718-7'));
    expect(hb.canonicalName, equals('Hemoglobin'));
    expect(hb.numericValue, equals(14.6));
    expect(hb.unit, equals('g/dL'));
    expect(hb.refLow, equals(12.0));
    expect(hb.refHigh, equals(15.5));

    final cr = draft2.observations.firstWhere(
      (o) => o.rawLabel == 'Creatinine',
    );
    expect(cr.canonicalCode, equals('2160-0'));
    expect(cr.numericValue, equals(0.95));

    final relearnResult = await learner.learnFromConfirmedDraft(
      document: report2,
      confirmedDraft: draft2,
    );
    expect(relearnResult, isA<Success<LearnedLayoutTemplate>>());
    expect(
      (relearnResult as Success<LearnedLayoutTemplate>).value.confirmedCount,
      equals(2),
    );
    final allTemplates =
        (await repository.listAll() as Success<List<LearnedLayoutTemplate>>)
            .value;
    expect(allTemplates, hasLength(1));
    expect(allTemplates.single.labelRules.containsKey('creatinine'), isTrue);
    expect(allTemplates.single.labelRules.containsKey('hb a'), isTrue);
  });

  test('falls back to LLM on header mutation, delimiter change, silent body drift, and >20% spatial shift', () async {
    const baseReport = IngestedPdfDocument(
      fileName: 'apex_base.pdf',
      sha256: 'hash-apex-base',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 190,
              top: 80,
              right: 240,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 290,
              top: 80,
              right: 330,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 390,
              top: 80,
              right: 450,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 190,
              top: 110,
              right: 220,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 290,
              top: 110,
              right: 325,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 390,
              top: 110,
              right: 460,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'Glucose',
              left: 40,
              top: 130,
              right: 100,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '92',
              left: 190,
              top: 130,
              right: 210,
              bottom: 142,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 290,
              top: 130,
              right: 330,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '70 - 99',
              left: 390,
              top: 130,
              right: 450,
              bottom: 142,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );

    await learner.learnFromConfirmedDraft(
      document: baseReport,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Panel',
        vendorName: 'Apex Pathology',
        strategyUsed: ExtractionStrategy.localLlm,
        overallConfidence: 0.92,
        observations: [
          ExtractedObservationDraft(
            id: 'a1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.2,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.92,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'a2',
            rawLabel: 'Glucose',
            canonicalCode: '2345-7',
            numericValue: 92,
            unit: 'mg/dL',
            refLow: 70,
            refHigh: 99,
            confidence: 0.92,
            sourcePage: 1,
          ),
        ],
      ),
    );

    // 1-2pt spatial jitter still hits the learned template without invoking LLM.
    const jitteredReport = IngestedPdfDocument(
      fileName: 'apex_jitter.pdf',
      sha256: 'hash-jitter',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 41,
              top: 40,
              right: 161,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 42,
              top: 80,
              right: 82,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 192,
              top: 80,
              right: 242,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 291,
              top: 80,
              right: 331,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 392,
              top: 80,
              right: 452,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 42,
              top: 110,
              right: 122,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.5',
              left: 192,
              top: 110,
              right: 222,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 291,
              top: 110,
              right: 326,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 392,
              top: 110,
              right: 462,
              bottom: 122,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final jitterRes = await pipeline.extract(jitteredReport);
    expect(llmRuntime.callCount, equals(0));
    expect(
      (jitterRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );

    // 1. Header column reorder / extra column -> LLM fallback.
    const reorderedHeaderDoc = IngestedPdfDocument(
      fileName: 'apex_reordered.pdf',
      sha256: 'hash-reordered',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: 'Apex Pathology\nTest   Units   Result   Reference   Flag\nHemoglobin   g/dL   14.2   12.0 - 15.5   N',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final reorderedRes = await pipeline.extract(reorderedHeaderDoc);
    expect(llmRuntime.callCount, equals(1));
    expect(
      (reorderedRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.localLlm),
    );

    // 2. Delimiter change -> LLM fallback.
    const colonDoc = IngestedPdfDocument(
      fileName: 'apex_colon.pdf',
      sha256: 'hash-colon',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: 'Apex Pathology\nHemoglobin: 14.2 g/dL (12.0 - 15.5)',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final colonRes = await pipeline.extract(colonDoc);
    expect(llmRuntime.callCount, equals(2));
    expect(
      (colonRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.localLlm),
    );

    // 3. Silent body drift (header identical so hash matches, but body swaps unit and value columns).
    const silentDriftDoc = IngestedPdfDocument(
      fileName: 'apex_silent_drift.pdf',
      sha256: 'hash-silent',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 190,
              top: 80,
              right: 240,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 290,
              top: 80,
              right: 330,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 390,
              top: 80,
              right: 450,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 190,
              top: 110,
              right: 225,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 290,
              top: 110,
              right: 320,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 390,
              top: 110,
              right: 460,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'Glucose',
              left: 40,
              top: 130,
              right: 100,
              bottom: 142,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 190,
              top: 130,
              right: 230,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '92',
              left: 290,
              top: 130,
              right: 310,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '70 - 99',
              left: 390,
              top: 130,
              right: 450,
              bottom: 142,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final silentRes = await pipeline.extract(silentDriftDoc);
    expect(llmRuntime.callCount, equals(3));
    expect(
      (silentRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.localLlm),
    );

    // 4. Spatial horizontal column shift > 20% page width changes columnBuckets -> LLM fallback.
    const shiftedDoc = IngestedPdfDocument(
      fileName: 'apex_shifted.pdf',
      sha256: 'hash-shifted',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 320,
              top: 80,
              right: 370,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 390,
              top: 80,
              right: 430,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 445,
              top: 80,
              right: 495,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 320,
              top: 110,
              right: 350,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 390,
              top: 110,
              right: 425,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 445,
              top: 110,
              right: 495,
              bottom: 122,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final shiftedRes = await pipeline.extract(shiftedDoc);
    expect(llmRuntime.callCount, equals(4));
    expect(
      (shiftedRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.localLlm),
    );
  });

  test('supports multi-page continuations, colon key-value layouts, and template deletion/reset', () async {
    const multiPageTabDoc = IngestedPdfDocument(
      fileName: 'multipage_tab.pdf',
      sha256: 'hash-mp',
      sizeBytes: 1200,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'North Lab\nTest\tResult\tUnit\tRange\nHemoglobin\t13.9\tg/dL\t12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose\t98\tmg/dL\t70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    await learner.learnFromConfirmedDraft(
      document: multiPageTabDoc,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Multi',
        vendorName: 'North Lab',
        strategyUsed: ExtractionStrategy.localLlm,
        overallConfidence: 0.95,
        observations: [
          ExtractedObservationDraft(
            id: 'm1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 13.9,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.95,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'm2',
            rawLabel: 'Glucose',
            canonicalCode: '2345-7',
            numericValue: 98,
            unit: 'mg/dL',
            refLow: 70,
            refHigh: 99,
            confidence: 0.95,
            sourcePage: 2,
          ),
        ],
      ),
    );

    final mpResult = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(0));
    final mpDraft = (mpResult as Success<ParsedReportDraft>).value;
    expect(mpDraft.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(mpDraft.observations, hasLength(2));
    expect(mpDraft.observations[0].sourcePage, equals(1));
    expect(mpDraft.observations[1].sourcePage, equals(2));

    const kvDoc1 = IngestedPdfDocument(
      fileName: 'clinic_kv_1.pdf',
      sha256: 'hash-kv1',
      sizeBytes: 500,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'City Clinic\nHemoglobin: 14.1 g/dL (12.0 - 15.5)\nUrine Ketones: Negative',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final kvLearn = await learner.learnFromConfirmedDraft(
      document: kvDoc1,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Clinic Check',
        vendorName: 'City Clinic',
        strategyUsed: ExtractionStrategy.localLlm,
        overallConfidence: 0.90,
        observations: [
          ExtractedObservationDraft(
            id: 'kv1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.1,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.92,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'kv2',
            rawLabel: 'Urine Ketones',
            textValue: 'Negative',
            confidence: 0.90,
            sourcePage: 1,
          ),
        ],
      ),
    );
    expect(kvLearn, isA<Success<LearnedLayoutTemplate>>());
    final kvTemplate = (kvLearn as Success<LearnedLayoutTemplate>).value;

    const kvDoc2 = IngestedPdfDocument(
      fileName: 'clinic_kv_2.pdf',
      sha256: 'hash-kv2',
      sizeBytes: 500,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText:
              'City Clinic\nGlucose: 101 mg/dL (70 - 99)\nUrine Ketones: Trace',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final kvResult = await pipeline.extract(kvDoc2);
    expect(llmRuntime.callCount, equals(0));
    final kvDraft = (kvResult as Success<ParsedReportDraft>).value;
    expect(kvDraft.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(kvDraft.observations, hasLength(2));
    expect(kvDraft.observations[0].numericValue, equals(101));
    expect(kvDraft.observations[1].textValue, equals('Trace'));

    // Deleting single template causes fallback to LLM for kvDoc2, while North Lab remains active.
    await repository.deleteById(kvTemplate.id);
    await pipeline.extract(kvDoc2);
    expect(llmRuntime.callCount, equals(1));

    final mpStillFast = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(1));
    expect(
      (mpStillFast as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );

    // Resetting all templates clears DB and forces LLM fallback on North Lab too.
    await repository.deleteAll();
    final remaining =
        (await repository.listAll() as Success<List<LearnedLayoutTemplate>>)
            .value;
    expect(remaining, isEmpty);

    final resetFallback = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(3));
    expect(
      (resetFallback as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.localLlm),
    );
  });
}

class _CountingLocalLlmRuntime implements LocalLlmRuntime {
  int callCount = 0;

  @override
  bool get isModelLoaded => true;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    callCount++;
    return Success(
      jsonEncode({
        'vendorName': 'Fallback Lab',
        'reportTitle': 'Fallback Panel',
        'observations': [
          {
            'label': 'Hemoglobin',
            'numericValue': 14.2,
            'unit': 'g/dL',
            'refLow': 12.0,
            'refHigh': 15.5,
            'sourcePage': 1,
          },
        ],
      }),
    );
  }
}
