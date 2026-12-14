import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/drift_fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/storage/attachment_blob_store.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:open_health/features/ingestion/domain/pdf_retention_policy.dart';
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
  late DriftFhirRecordRepository recordRepository;
  late DriftPdfRetentionSettingsRepository retentionSettings;
  late PdfIngestionService service;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_ingest_test_');
    final dbFile = File(p.join(tempDir.path, 'ingest.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'ingest-test-passphrase',
        runInBackground: false,
      ),
    );
    final zstd = HostZstdCompressionCodec();
    blobStore = AttachmentBlobStore(db, zstd);
    recordRepository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(zstd),
      normalizer: MetricNormalizer(),
    );
    retentionSettings = DriftPdfRetentionSettingsRepository(db);
    service = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionSettings,
      blobStore: blobStore,
      recordRepository: recordRepository,
    );

    await recordRepository.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Alex Rivera',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'OpenHealth',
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

  test('rejects invalid non-PDF bytes with ValidationFailure', () async {
    final result = await service.inspectPdf(
      pdfBytes: Uint8List.fromList([1, 2, 3, 4, 5]),
      fileName: 'corrupt.pdf',
    );
    expect(result, isA<Failure<IngestedPdfDocument>>());
    expect(
      (result as Failure<IngestedPdfDocument>).error,
      isA<ValidationFailure>(),
    );
  });

  test('extracts text blocks from digital lab PDF and flags image-only PDF as scanned', () async {
    final digitalPdf = await _buildDigitalLabPdf();
    final digitalResult = await service.inspectPdf(
      pdfBytes: digitalPdf,
      fileName: 'quest_cbc.pdf',
    );
    expect(digitalResult, isA<Success<IngestedPdfDocument>>());
    final digitalDoc = (digitalResult as Success<IngestedPdfDocument>).value;
    expect(digitalDoc.pages, hasLength(1));
    expect(digitalDoc.hasScannedPages, isFalse);
    expect(digitalDoc.combinedText, contains('Quest Diagnostics'));
    expect(digitalDoc.combinedText, contains('Hemoglobin'));
    expect(digitalDoc.pages.first.blocks, isNotEmpty);

    final preview = await service.renderPreview(
      pdfBytes: digitalPdf,
      pageNumber: 1,
      targetDpi: 144,
    );
    expect(preview, isA<Success<RenderedPagePreview>>());
    final rendered = (preview as Success<RenderedPagePreview>).value;
    expect(rendered.width, greaterThan(1000));
    expect(
      rendered.rgbaBytes.length,
      equals(rendered.width * rendered.height * 4),
    );

    final scannedPdf = await _buildImageOnlyPdf();
    final scannedResult = await service.inspectPdf(
      pdfBytes: scannedPdf,
      fileName: 'scanned_scan.pdf',
    );
    expect(scannedResult, isA<Success<IngestedPdfDocument>>());
    final scannedDoc = (scannedResult as Success<IngestedPdfDocument>).value;
    expect(scannedDoc.pages, hasLength(1));
    expect(scannedDoc.hasScannedPages, isTrue);
    expect(scannedDoc.pages.first.isLikelyScanned, isTrue);
  });

  test('enforces global retention policy and per-import overrides while preserving FHIR records', () async {
    final pdfBytes = await _buildDigitalLabPdf();
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Quest Diagnostics',
    );

    final reportKeep = FhirDiagnosticReport(
      id: 'rep-keep',
      patientId: 'p1',
      title: 'Quest CBC',
      effectiveDateTime: DateTime.utc(2026, 6, 1),
      observationIds: const ['obs-keep'],
      provenance: provenance,
    );
    final obsKeep = FhirObservation(
      id: 'obs-keep',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Hemoglobin'),
      effectiveDateTime: DateTime.utc(2026, 6, 1),
      valueQuantity: const FhirQuantity(value: 14.4, unit: 'g/dL'),
      provenance: provenance,
    );

    final keepResult = await service.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: reportKeep,
      observations: [obsKeep],
    );
    expect(keepResult, isA<Success<FhirDiagnosticReport>>());
    final savedKeep = (keepResult as Success<FhirDiagnosticReport>).value;
    expect(savedKeep.attachmentSha256, isNotNull);

    final restoredPdf = await blobStore.get(savedKeep.attachmentSha256!);
    expect((restoredPdf as Success<Uint8List>).value, equals(pdfBytes));

    final reportDiscardOverride = FhirDiagnosticReport(
      id: 'rep-override-discard',
      patientId: 'p1',
      title: 'Quest Metabolic',
      effectiveDateTime: DateTime.utc(2026, 6, 2),
      observationIds: const ['obs-override-discard'],
      provenance: provenance,
    );
    final obsOverrideDiscard = FhirObservation(
      id: 'obs-override-discard',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2026, 6, 2),
      valueQuantity: const FhirQuantity(value: 92, unit: 'mg/dL'),
      provenance: provenance,
    );

    final overrideDiscardResult = await service.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: reportDiscardOverride,
      observations: [obsOverrideDiscard],
      retainPdfOverride: false,
    );
    expect(
      (overrideDiscardResult as Success<FhirDiagnosticReport>)
          .value
          .attachmentSha256,
      isNull,
    );

    final loadedOverride = await recordRepository.getReportWithObservations(
      'rep-override-discard',
    );
    expect(
      (loadedOverride as Success<ReportWithObservations?>).value!.observations,
      hasLength(1),
    );

    await retentionSettings.setGlobalMode(
      PdfRetentionMode.discardAfterVerification,
    );
    final reportGlobalDiscard = FhirDiagnosticReport(
      id: 'rep-global-discard',
      patientId: 'p1',
      title: 'Quest Lipid',
      effectiveDateTime: DateTime.utc(2026, 6, 3),
      observationIds: const ['obs-global-discard'],
      provenance: provenance,
    );
    final obsGlobalDiscard = FhirObservation(
      id: 'obs-global-discard',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'LDL'),
      effectiveDateTime: DateTime.utc(2026, 6, 3),
      valueQuantity: const FhirQuantity(value: 95, unit: 'mg/dL'),
      provenance: provenance,
    );

    final globalDiscardResult = await service.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: reportGlobalDiscard,
      observations: [obsGlobalDiscard],
    );
    expect(
      (globalDiscardResult as Success<FhirDiagnosticReport>)
          .value
          .attachmentSha256,
      isNull,
    );

    final overrideKeepResult = await service.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: reportGlobalDiscard.copyWith(),
      observations: [obsGlobalDiscard],
      retainPdfOverride: true,
    );
    expect(
      (overrideKeepResult as Success<FhirDiagnosticReport>)
          .value
          .attachmentSha256,
      equals(savedKeep.attachmentSha256),
    );
  });

  test('discardRetainedPdf deletes unreferenced attachment blob without losing FHIR records', () async {
    final pdfBytes = await _buildDigitalLabPdf();
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'LabCorp',
    );

    await service.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: FhirDiagnosticReport(
        id: 'rep-1',
        patientId: 'p1',
        title: 'CBC',
        effectiveDateTime: DateTime.utc(2026, 7, 1),
        observationIds: const ['obs-1'],
        provenance: provenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-1',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: DateTime.utc(2026, 7, 1),
          valueQuantity: const FhirQuantity(value: 13.8, unit: 'g/dL'),
          provenance: provenance,
        ),
      ],
    );

    expect(await db.select(db.attachments).get(), hasLength(1));

    final discarded = await service.discardRetainedPdf('rep-1');
    expect((discarded as Success<bool>).value, isTrue);
    expect(await db.select(db.attachments).get(), isEmpty);

    final loaded = await recordRepository.getReportWithObservations('rep-1');
    final reportAndObs = (loaded as Success<ReportWithObservations?>).value!;
    expect(reportAndObs.report.attachmentSha256, isNull);
    expect(reportAndObs.observations, hasLength(1));
    expect(
      reportAndObs.observations.first.normalizedValue,
      closeTo(13.8, 0.01),
    );
  });
}

Future<Uint8List> _buildDigitalLabPdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Quest Diagnostics Laboratory Report'),
          pw.Text('Patient: Alex Rivera   Date: 2026-06-01'),
          pw.Text('Hemoglobin   14.4   g/dL   12.0 - 17.5'),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<Uint8List> _buildImageOnlyPdf() async {
  final doc = pw.Document();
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
