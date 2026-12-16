import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/storage/attachment_blob_store.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/domain/report_import_workflow_service.dart';
import 'package:vitarca/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_file_picker.dart';
import 'package:vitarca/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:vitarca/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:vitarca/features/parsing/data/drift_layout_template_repository.dart';
import 'package:vitarca/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:vitarca/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:vitarca/features/parsing/domain/layout_fingerprinter.dart';
import 'package:vitarca/features/parsing/domain/layout_template_learner.dart';
import 'package:vitarca/features/parsing/domain/learned_template_extractor.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';
import 'package:vitarca/features/parsing/domain/parsing_pipeline.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
import '../../support/test_pdf_engine.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late MetricNormalizer normalizer;
  late ReportImportWorkflowService workflow;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_import_wf_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'import_wf.db')),
        passphrase: 'import-wf-test-key',
        runInBackground: false,
      ),
    );
    final zstd = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(zstd);
    blobStore = AttachmentBlobStore(db, zstd);
    normalizer = MetricNormalizer();
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );

    final ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );
    const fingerprinter = LayoutFingerprinter();
    final learnedExtractor = LearnedTemplateExtractor(
      fingerprinter: fingerprinter,
      repository: templateRepo,
      normalizer: normalizer,
    );
    final heuristicExtractor = HeuristicReportExtractor(normalizer);

    workflow = ReportImportWorkflowService(
      pdfIngestionService: ingestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [learnedExtractor, heuristicExtractor],
      ),
      draftToFhirMapper: DraftToFhirMapper(normalizer),
      layoutTemplateLearner: LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: templateRepo,
      ),
      retentionSettingsRepository: retentionRepo,
      metricNormalizer: normalizer,
    );

    await fhirRepo.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Priya Sharma',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'VitArca',
        ),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('keeps text-page results and says scanned pages were skipped when the build has no OCR', () async {
    final pdf = await _buildTextAndScannedPdf();

    final result = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'mixed.pdf', bytes: pdf),
    );

    expect(result, isA<Success<PreparedPdfImport>>());
    final draft = (result as Success<PreparedPdfImport>).value.initialDraft;
    expect(draft.observations, hasLength(1));
    expect(
      draft.warnings.first,
      ReportImportWorkflowService.scannedPagesUnreadableWarning,
    );
    expect(draft.warnings, isNot(contains(scannedPagesIncompleteTextWarning)));
  });

  test('reads scanned pages through OCR and omits the no-OCR warning when OCR is available', () async {
    final withOcr = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: workflow.parsingPipeline,
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: workflow.metricNormalizer,
      ocrDocumentEnricher: OcrDocumentEnricher(
        pdfEngine: TestPdfEngine(),
        ocrEngine: const _LabTextOcrEngine(),
      ),
    );
    final pdf = await _buildTextAndScannedPdf();

    final result = await withOcr.extractFromPdf(
      file: PickedPdfFile(fileName: 'mixed.pdf', bytes: pdf),
    );

    expect(result, isA<Success<PreparedPdfImport>>());
    final draft = (result as Success<PreparedPdfImport>).value.initialDraft;
    expect(draft.observations, hasLength(2));
    expect(
      draft.warnings,
      isNot(
        contains(ReportImportWorkflowService.scannedPagesUnreadableWarning),
      ),
    );
  });

  test('applies user edits to persisted FHIR records, learns vendor template, and matches second report via learned template', () async {
    final firstPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Diagnostics Lab',
      dateLine: 'Date: 2026-05-10',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 92 | mg/dL | 70 - 99',
        'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
      ],
    );

    final preparedResult = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'metro_may.pdf', bytes: firstPdf),
    );
    expect(preparedResult, isA<Success<PreparedPdfImport>>());
    final prepared = (preparedResult as Success<PreparedPdfImport>).value;
    expect(prepared.initialDraft.observations, hasLength(2));

    // Edit first observation (change value to 118 so it becomes High, and edit title).
    final firstObs = prepared.initialDraft.observations.first;
    final editedFirst = workflow.applyUserEdit(
      id: firstObs.id,
      existing: firstObs,
      input: const ObservationEditInput(
        rawLabel: 'Fasting Blood Sugar',
        numericValue: 118,
        unit: 'mg/dL',
        refLow: 70,
        refHigh: 99,
        rawReferenceText: '70 - 99',
        sourcePage: 1,
      ),
    );
    // Re-resolved LOINC should remain Fasting Glucose (2345-7) via FBS alias.
    expect(editedFirst.canonicalCode, equals('2345-7'));
    expect(editedFirst.confidence, equals(1.0));
    expect(editedFirst.needsReview, isFalse);

    final reviewedDraft = prepared.initialDraft.copyWith(
      reportTitle: 'May Blood Sugar & CBC',
      vendorName: 'Metro Diagnostics Lab',
      observations: [editedFirst, prepared.initialDraft.observations[1]],
    );

    final commitResult = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prepared.pdfBytes,
      document: prepared.document,
      reviewedDraft: reviewedDraft,
      retainPdf: true,
      learnLayoutTemplate: true,
    );
    expect(commitResult, isA<Success<CommittedReportImport>>());
    final committed = (commitResult as Success<CommittedReportImport>).value;
    expect(committed.retainedPdf, isTrue);
    expect(committed.templateLearned, isTrue);
    expect(committed.report.attachmentSha256, isNotNull);

    final loaded = await fhirRepo.getReportWithObservations(
      committed.report.id,
    );
    final reportAndObs = (loaded as Success<ReportWithObservations?>).value!;
    expect(reportAndObs.report.title, equals('May Blood Sugar & CBC'));
    expect(reportAndObs.observations, hasLength(2));

    final glucose = reportAndObs.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.normalizedValue, closeTo(118, 0.01));
    expect(glucose.interpretation, equals(ObservationInterpretation.high));

    // Second report with same layout should match LearnedTemplateExtractor fast-path.
    final secondPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Diagnostics Lab',
      dateLine: 'Date: 2026-06-12',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 88 | mg/dL | 70 - 99',
        'Hemoglobin | 13.9 | g/dL | 12.0 - 15.5',
      ],
    );
    final secondPrepared = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'metro_jun.pdf', bytes: secondPdf),
    );
    expect(secondPrepared, isA<Success<PreparedPdfImport>>());
    final secondDraft =
        (secondPrepared as Success<PreparedPdfImport>).value.initialDraft;
    expect(
      secondDraft.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
    expect(secondDraft.observations, hasLength(2));
  });

  test('respects per-import PDF retention overrides in both directions', () async {
    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Quest Diagnostics',
      dateLine: 'Date: 2026-07-01',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Hemoglobin | 14.1 | g/dL | 12.0 - 15.5',
      ],
    );

    // Global keepCompressed -> per-import retainPdf: false discards blob.
    await retentionRepo.setGlobalMode(PdfRetentionMode.keepCompressed);
    final prep1 = (await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'q1.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;
    expect(prep1.defaultRetainPdf, isTrue);

    final commitDiscard = (await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prep1.pdfBytes,
      document: prep1.document,
      reviewedDraft: prep1.initialDraft,
      retainPdf: false,
    ) as Success<CommittedReportImport>).value;
    expect(commitDiscard.retainedPdf, isFalse);
    expect(commitDiscard.report.attachmentSha256, isNull);
    expect(await db.select(db.attachments).get(), isEmpty);

    // Global discardAfterVerification -> per-import retainPdf: true saves blob.
    await retentionRepo.setGlobalMode(
      PdfRetentionMode.discardAfterVerification,
    );
    final prep2 = (await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'q2.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;
    expect(prep2.defaultRetainPdf, isFalse);

    final commitKeep = (await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prep2.pdfBytes,
      document: prep2.document,
      reviewedDraft: prep2.initialDraft,
      retainPdf: true,
    ) as Success<CommittedReportImport>).value;
    expect(commitKeep.retainedPdf, isTrue);
    expect(commitKeep.report.attachmentSha256, isNotNull);
    expect(await db.select(db.attachments).get(), hasLength(1));
  });

  test('rejects invalid commit drafts before touching DB and still commits when layout learning cannot infer table columns', () async {
    final unstructuredPdf = await _buildUnstructuredPdf();
    final inspected =
        (await workflow.inspectDocument(
              PickedPdfFile(
                fileName: 'manual_note.pdf',
                bytes: unstructuredPdf,
              ),
            ) as Success<
              ({IngestedPdfDocument document, bool defaultRetainPdf})
            >)
            .value;

    final emptyDraft = workflow.createManualDraft(inspected.document);
    final invalidCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: emptyDraft,
      retainPdf: false,
    );
    expect(invalidCommit, isA<Failure<CommittedReportImport>>());
    expect(
      (invalidCommit as Failure<CommittedReportImport>).error,
      isA<ValidationFailure>(),
    );
    final reportsBefore = await fhirRepo.listReportsForProfile('p1');
    expect(
      (reportsBefore as Success<List<FhirDiagnosticReport>>).value,
      isEmpty,
    );

    final manualObs = workflow.applyUserEdit(
      id: 'manual-1',
      input: const ObservationEditInput(
        rawLabel: 'Custom Biomarker XYZ',
        numericValue: 42.5,
        unit: 'U/L',
        refLow: 10,
        refHigh: 50,
        sourcePage: 1,
      ),
    );
    expect(manualObs.canonicalCode, isNull);

    final validManualCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: emptyDraft.copyWith(
        reportTitle: 'Manual Entry Panel',
        vendorName: 'Local Clinic',
        observations: [manualObs],
      ),
      retainPdf: false,
      learnLayoutTemplate: true,
    );
    expect(validManualCommit, isA<Success<CommittedReportImport>>());
    final committed =
        (validManualCommit as Success<CommittedReportImport>).value;
    expect(committed.observationCount, equals(1));
    expect(committed.templateLearned, isFalse);
    expect(committed.templateLearningWarning, isNotNull);
  });

  test('audits missing or unrecognized units during extraction and never silently stamps canonical unit on empty draft unit', () async {
    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Regional Clinic',
      dateLine: 'Date: 2026-08-05',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 5.8 | | 3.9 - 5.5',
        'Hemoglobin | 14.0 | mg/L | 12.0 - 16.0',
      ],
    );

    final preparedResult = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'regional.pdf', bytes: pdfBytes),
    );
    expect(preparedResult, isA<Success<PreparedPdfImport>>());
    final draft =
        (preparedResult as Success<PreparedPdfImport>).value.initialDraft;

    final glucose = draft.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.unit, equals('mmol/L'));
    expect(glucose.needsReview, isTrue);
    expect(
      glucose.reviewReasons.any((r) => r.contains('Unit inferred as mmol/L')),
      isTrue,
    );

    final hb = draft.observations.firstWhere((o) => o.canonicalCode == '718-7');
    expect(hb.unit, equals('mg/L'));
    expect(hb.needsReview, isTrue);
    expect(
      hb.reviewReasons.any((r) => r.contains('Unrecognized unit "mg/L"')),
      isTrue,
    );

    final mapper = DraftToFhirMapper(normalizer);
    final mapped = mapper.map(
      draft: const ParsedReportDraft(
        reportTitle: 'Missing Unit Check',
        vendorName: 'Regional Clinic',
        observations: [
          ExtractedObservationDraft(
            id: 'obs-no-unit',
            rawLabel: 'Fasting Glucose',
            canonicalCode: '2345-7',
            numericValue: 5.8,
            unit: null,
            confidence: 0.9,
            sourcePage: 1,
          ),
        ],
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
      ),
      patientId: 'p1',
      reportId: 'rep-no-unit',
    );
    expect(mapped.observations.single.valueQuantity?.unit, equals(''));
  });
}

Future<Uint8List> _buildPipeLabPdf({
  required String vendorHeader,
  required String dateLine,
  required List<String> rows,
}) async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(vendorHeader),
          pw.Text('Patient: Priya Sharma'),
          pw.Text(dateLine),
          for (final row in rows) pw.Text(row),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<Uint8List> _buildUnstructuredPdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Local Clinic Narrative Discharge Summary'),
          pw.Text('Patient seen for routine annual physical examination.'),
          pw.Text('No structured laboratory table is present in this note.'),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<Uint8List> _buildTextAndScannedPdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Metro Diagnostics Lab'),
          pw.Text('Patient: Priya Sharma'),
          pw.Text('Date: 2026-05-10'),
          pw.Text('Test | Result | Unit | Reference Range'),
          pw.Text('Hemoglobin | 14.2 | g/dL | 12.0 - 15.5'),
        ],
      ),
    ),
  );
  final rawImg = pw_pdf.PdfImage(
    doc.document,
    image: Uint8List(4 * 4 * 4),
    width: 4,
    height: 4,
  );
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Center(child: pw.Image(pw.ImageProxy(rawImg))),
    ),
  );
  return doc.save();
}

class _LabTextOcrEngine implements OcrEngine {
  const _LabTextOcrEngine();

  @override
  bool get isAvailable => true;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    return const Success(
      'Test | Result | Unit | Reference Range\n'
      'Fasting Glucose | 92 | mg/dL | 70 - 99',
    );
  }
}
