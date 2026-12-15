import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/drift_fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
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
import 'package:open_health/features/profiles/data/drift_profile_repository.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/profiles/domain/profile_service.dart';
import 'package:open_health/features/records/domain/records_models.dart';
import 'package:open_health/features/records/domain/records_service.dart';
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
  late DriftProfileRepository profileRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late PdfIngestionService ingestionService;
  late RecordsService recordsService;
  late String aaravId;
  late String priyaId;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_records_svc_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'records_service.db')),
        passphrase: 'records-service-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final normalizer = MetricNormalizer();
    blobStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
    ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );
    recordsService = RecordsService(
      recordRepository: fhirRepo,
      metricNormalizer: normalizer,
      attachmentStore: blobStore,
      pdfEngine: TestPdfEngine(),
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );

    final profileService = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
    final aaravSnap = (await profileService.createProfile(
      const ProfileInput(displayName: 'Aarav Sharma'),
    ) as Success<ProfilesSnapshot>).value;
    aaravId = aaravSnap.profiles.first.id;
    final priyaSnap = (await profileService.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
      makeActive: false,
    ) as Success<ProfilesSnapshot>).value;
    priyaId = priyaSnap.profiles
        .firstWhere((p) => p.displayName == 'Priya Sharma')
        .id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedDiverseRecords() async {
    final pdfBytes = await _buildMultiPagePdf([
      'Thyrocare Diagnostics\nFBS 112 mg/dL\nHbA1c 6.1 %',
      'Lipid Profile\nLDL-C 138 mg/dL\nTriglycerides 126 mg/dL',
    ]);

    const thyrocare = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Thyrocare Diagnostics',
    );
    final decDate = DateTime.utc(2026, 12, 12);
    final decReport = FhirDiagnosticReport(
      id: 'rep-dec',
      patientId: aaravId,
      title: 'Comprehensive Metabolic & Lipid Panel',
      effectiveDateTime: decDate,
      observationIds: const [
        'obs-fbs',
        'obs-a1c',
        'obs-ldl',
        'obs-tg',
        'obs-tsh',
        'obs-ketones',
        'obs-custom',
      ],
      provenance: thyrocare,
    );
    final decObs = [
      FhirObservation(
        id: 'obs-fbs',
        patientId: aaravId,
        code: const FhirCodeableConcept(text: 'FBS'),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 70, unit: 'mg/dL'),
            high: FhirQuantity(value: 99, unit: 'mg/dL'),
          ),
        ],
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-a1c',
        patientId: aaravId,
        code: const FhirCodeableConcept(
          coding: [
            FhirCoding(
              system: MetricNormalizer.loincSystem,
              code: '4548-4',
              display: 'Hemoglobin A1c',
            ),
          ],
          text: 'HbA1c (HPLC)',
        ),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 6.1, unit: '%'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 4.0, unit: '%'),
            high: FhirQuantity(value: 5.6, unit: '%'),
          ),
        ],
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-ldl',
        patientId: aaravId,
        code: const FhirCodeableConcept(
          coding: [
            FhirCoding(
              system: MetricNormalizer.loincSystem,
              code: '13457-7',
              display: 'LDL Cholesterol',
            ),
          ],
          text: 'LDL-C Direct',
        ),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 138, unit: 'mg/dL'),
        referenceRange: const [
          FhirReferenceRange(high: FhirQuantity(value: 99, unit: 'mg/dL')),
        ],
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-tg',
        patientId: aaravId,
        code: const FhirCodeableConcept(text: 'Triglycerides'),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 126, unit: 'mg/dL'),
        referenceRange: const [
          FhirReferenceRange(high: FhirQuantity(value: 149, unit: 'mg/dL')),
        ],
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-tsh',
        patientId: aaravId,
        code: const FhirCodeableConcept(text: 'TSH'),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 2.3, unit: 'uIU/mL'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 0.4, unit: 'uIU/mL'),
            high: FhirQuantity(value: 4.0, unit: 'uIU/mL'),
          ),
        ],
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-ketones',
        patientId: aaravId,
        code: const FhirCodeableConcept(text: 'Urine Ketones'),
        effectiveDateTime: decDate,
        valueString: 'Negative',
        referenceRange: const [FhirReferenceRange(text: 'Negative')],
        interpretation: ObservationInterpretation.normal,
        provenance: thyrocare,
      ),
      FhirObservation(
        id: 'obs-custom',
        patientId: aaravId,
        code: const FhirCodeableConcept(text: 'Vitamin D3 Check'),
        effectiveDateTime: decDate,
        valueQuantity: const FhirQuantity(value: 21, unit: 'ng/mL'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 30, unit: 'ng/mL'),
            high: FhirQuantity(value: 100, unit: 'ng/mL'),
          ),
        ],
        provenance: thyrocare,
      ),
    ];

    final committed = await ingestionService.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: decReport,
      observations: decObs,
      retainPdfOverride: true,
    );
    expect(committed, isA<Success<FhirDiagnosticReport>>());

    const omron = SourceProvenance(
      sourceType: RecordSourceType.vendorDevice,
      sourceName: 'Omron Connect',
    );
    final novDate = DateTime.utc(2026, 11, 5);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-nov',
        patientId: aaravId,
        title: 'Blood Pressure Log Summary',
        effectiveDateTime: novDate,
        observationIds: const ['obs-sbp'],
        provenance: omron,
      ),
      observations: [
        FhirObservation(
          id: 'obs-sbp',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Systolic BP'),
          effectiveDateTime: novDate,
          valueQuantity: const FhirQuantity(value: 118, unit: 'mm[Hg]'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 90, unit: 'mm[Hg]'),
              high: FhirQuantity(value: 120, unit: 'mm[Hg]'),
            ),
          ],
          provenance: omron,
        ),
      ],
    );

    const hc = SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Health Connect',
    );
    final febDate = DateTime.utc(2026, 2, 10);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-feb',
        patientId: aaravId,
        title: 'Winter Liver & HR Sync',
        effectiveDateTime: febDate,
        observationIds: const ['obs-alt'],
        provenance: hc,
      ),
      observations: [
        FhirObservation(
          id: 'obs-alt',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'SGPT'),
          effectiveDateTime: febDate,
          valueQuantity: const FhirQuantity(value: 32, unit: 'U/L'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 7, unit: 'U/L'),
              high: FhirQuantity(value: 55, unit: 'U/L'),
            ),
          ],
          provenance: hc,
        ),
      ],
    );

    const priyaLab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo Diagnostics',
    );
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-priya-isolated',
        patientId: priyaId,
        title: 'Priya Isolated Report',
        effectiveDateTime: DateTime.utc(2026, 12, 1),
        observationIds: const ['obs-priya-1'],
        provenance: priyaLab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-priya-1',
          patientId: priyaId,
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: DateTime.utc(2026, 12, 1),
          valueQuantity: const FhirQuantity(value: 88, unit: 'mg/dL'),
          provenance: priyaLab,
        ),
      ],
    );
  }

  test(
    'loads chronological profile-isolated timeline and groups by month',
    () async {
      await seedDiverseRecords();

      final timelineResult = await recordsService.loadTimeline(aaravId);
      expect(timelineResult, isA<Success<List<RecordTimelineEntry>>>());
      final entries =
          (timelineResult as Success<List<RecordTimelineEntry>>).value;

      expect(entries.map((e) => e.report.id), [
        'rep-dec',
        'rep-nov',
        'rep-feb',
      ]);
      expect(entries.first.normalCount, equals(3));
      expect(entries.first.abnormalCount, equals(4));
      expect(entries.first.hasRetainedPdf, isTrue);

      final groups = recordsService.groupByMonth(entries);
      expect(groups.map((g) => g.label), [
        'December 2026',
        'November 2026',
        'February 2026',
      ]);

      final priyaDetail = await recordsService.loadReportDetail(
        profileId: priyaId,
        reportId: 'rep-dec',
      );
      expect((priyaDetail as Success<ReportDetailData?>).value, isNull);
    },
  );

  test('searches across metric aliases, raw labels, qualitative text, vendors, and source types', () async {
    await seedDiverseRecords();
    final entries = (await recordsService.loadTimeline(
      aaravId,
    ) as Success<List<RecordTimelineEntry>>).value;

    final fbsMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'FBS'),
    );
    expect(fbsMatches, hasLength(1));
    expect(fbsMatches.single.report.id, equals('rep-dec'));
    expect(fbsMatches.single.matchedObservations, hasLength(1));
    expect(
      fbsMatches.single.matchedObservations.single.canonicalDisplayName,
      equals('Fasting Glucose'),
    );

    final aliasMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'tg'),
    );
    expect(aliasMatches, hasLength(1));
    expect(
      aliasMatches.single.matchedObservations.single.canonicalCode,
      equals('2571-8'),
    );

    final a1cMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'a1c'),
    );
    expect(a1cMatches, hasLength(1));
    expect(
      a1cMatches.single.matchedObservations.single.canonicalCode,
      equals('4548-4'),
    );

    final altAliasMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'alanine aminotransferase'),
    );
    expect(altAliasMatches, hasLength(1));
    expect(altAliasMatches.single.report.id, equals('rep-feb'));

    final qualMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'negative'),
    );
    expect(qualMatches, hasLength(1));
    expect(
      qualMatches.single.matchedObservations.single.observation.id,
      equals('obs-ketones'),
    );

    final vendorMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'omron'),
    );
    expect(vendorMatches.map((e) => e.report.id), ['rep-nov']);

    final sourceMatches = recordsService.filterEntries(
      entries,
      const RecordsSearchFilter(query: 'health connect'),
    );
    expect(sourceMatches.map((e) => e.report.id), ['rep-feb']);
  });

  test(
    'filters by flaggedOnly, sourceType, preset date ranges, and custom range',
    () async {
      await seedDiverseRecords();
      final entries = (await recordsService.loadTimeline(
        aaravId,
      ) as Success<List<RecordTimelineEntry>>).value;

      final flagged = recordsService.filterEntries(
        entries,
        const RecordsSearchFilter(flaggedOnly: true),
      );
      expect(flagged.map((e) => e.report.id), ['rep-dec']);

      final deviceOnly = recordsService.filterEntries(
        entries,
        const RecordsSearchFilter(sourceType: RecordSourceType.vendorDevice),
      );
      expect(deviceOnly.map((e) => e.report.id), ['rep-nov']);

      final last30Days = recordsService.filterEntries(
        entries,
        const RecordsSearchFilter(dateRange: RecordsDateRange.last30Days),
      );
      expect(last30Days.map((e) => e.report.id), ['rep-dec']);

      final last6Months = recordsService.filterEntries(
        entries,
        const RecordsSearchFilter(dateRange: RecordsDateRange.last6Months),
      );
      expect(last6Months.map((e) => e.report.id), ['rep-dec', 'rep-nov']);

      final customRange = recordsService.filterEntries(
        entries,
        RecordsSearchFilter(
          dateRange: RecordsDateRange.custom,
          customStartDate: DateTime(2026, 2, 1),
          customEndDate: DateTime(2026, 11, 10),
        ),
      );
      expect(customRange.map((e) => e.report.id), ['rep-nov', 'rep-feb']);
    },
  );

  test('groups report detail into clinical panels, filters by status, loads retained PDF, and handles discarded PDF cleanly', () async {
    await seedDiverseRecords();

    final detailResult = await recordsService.loadReportDetail(
      profileId: aaravId,
      reportId: 'rep-dec',
    );
    expect(detailResult, isA<Success<ReportDetailData?>>());
    final detail = (detailResult as Success<ReportDetailData?>).value!;

    expect(detail.normalCount, equals(3));
    expect(detail.abnormalCount, equals(4));
    expect(detail.hasRetainedPdf, isTrue);
    expect(detail.attachmentMeta, isNotNull);
    expect(detail.attachmentMeta!.originalSizeBytes, greaterThan(0));

    expect(detail.panels.map((p) => p.panelName), [
      'Blood Sugar & Metabolic',
      'Lipid Profile',
      'Thyroid Panel',
      'Other Results',
    ]);

    final outOfRangeOnly = recordsService.filterPanels(
      detail.panels,
      ReportDetailFilter.outOfRange,
    );
    expect(outOfRangeOnly.map((p) => p.panelName), [
      'Blood Sugar & Metabolic',
      'Lipid Profile',
      'Other Results',
    ]);
    expect(
      outOfRangeOnly
          .expand((p) => p.observations)
          .every((o) => isAbnormalInterpretation(o.interpretation)),
      isTrue,
    );

    final pdfDocResult = await recordsService.loadRetainedPdf(detail.report);
    expect(pdfDocResult, isA<Success<RetainedPdfDocument>>());
    final pdfDoc = (pdfDocResult as Success<RetainedPdfDocument>).value;
    expect(pdfDoc.pageCount, equals(2));

    final page2Result = await recordsService.renderRetainedPdfPage(
      pdfBytes: pdfDoc.pdfBytes,
      pageNumber: 2,
    );
    expect(page2Result, isA<Success<RenderedPagePreview>>());
    expect(
      (page2Result as Success<RenderedPagePreview>).value.pageNumber,
      equals(2),
    );

    final discardResult = await ingestionService.discardRetainedPdf('rep-dec');
    expect(discardResult, isA<Success<bool>>());
    expect((discardResult as Success<bool>).value, isTrue);

    final afterDiscard = (await recordsService.loadReportDetail(
      profileId: aaravId,
      reportId: 'rep-dec',
    ) as Success<ReportDetailData?>).value!;
    expect(afterDiscard.hasRetainedPdf, isFalse);
    expect(afterDiscard.isDiscardedLabPdf, isTrue);
    expect(afterDiscard.attachmentMeta, isNull);
    expect(afterDiscard.observations, hasLength(7));

    final missingPdfResult = await recordsService.loadRetainedPdf(
      afterDiscard.report,
    );
    expect(missingPdfResult, isA<Failure<RetainedPdfDocument>>());
    expect(
      (missingPdfResult as Failure<RetainedPdfDocument>).error,
      isA<ValidationFailure>(),
    );
  });
}

Future<Uint8List> _buildMultiPagePdf(List<String> pageBodies) async {
  final doc = pw.Document();
  for (final body in pageBodies) {
    doc.addPage(
      pw.Page(
        pageFormat: pw_pdf.PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [for (final line in body.split('\n')) pw.Text(line)],
        ),
      ),
    );
  }
  return doc.save();
}
