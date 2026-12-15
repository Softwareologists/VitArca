import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/app.dart';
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
import 'package:open_health/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:open_health/features/parsing/data/drift_layout_template_repository.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_controller.dart';
import 'package:open_health/features/profiles/data/drift_profile_repository.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/profiles/domain/profile_service.dart';
import 'package:open_health/features/profiles/presentation/profiles_controller.dart';
import 'package:open_health/features/records/presentation/records_controller.dart';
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
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late PdfIngestionService ingestionService;
  late String aaravId;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_records_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'records_ui.db')),
        passphrase: 'records-ui-test-key',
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
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
    ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );

    final profileService = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
    final snapshot = (await profileService.createProfile(
      const ProfileInput(displayName: 'Aarav Sharma'),
    ) as Success<ProfilesSnapshot>).value;
    aaravId = snapshot.profiles.single.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedReports() async {
    final retainedPdfBytes = await _buildTwoPagePdf();
    const thyrocare = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Thyrocare Diagnostics',
    );
    final decDate = DateTime.utc(2026, 12, 12);
    await ingestionService.commitReportWithRetention(
      pdfBytes: retainedPdfBytes,
      retainPdfOverride: true,
      report: FhirDiagnosticReport(
        id: 'rep-thyrocare',
        patientId: aaravId,
        title: 'Metabolic & Lipid Panel',
        effectiveDateTime: decDate,
        observationIds: const ['obs-fbs', 'obs-ldl', 'obs-hdl', 'obs-ketones'],
        provenance: thyrocare,
      ),
      observations: [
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
          id: 'obs-hdl',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'HDL Cholesterol'),
          effectiveDateTime: decDate,
          valueQuantity: const FhirQuantity(value: 52, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 40, unit: 'mg/dL'),
              high: FhirQuantity(value: 100, unit: 'mg/dL'),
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
      ],
    );

    const omron = SourceProvenance(
      sourceType: RecordSourceType.vendorDevice,
      sourceName: 'Omron Connect',
    );
    final novDate = DateTime.utc(2026, 11, 5);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-omron',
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

    const lal = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Dr. Lal PathLabs',
    );
    final sepDate = DateTime.utc(2026, 9, 18);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-lal',
        patientId: aaravId,
        title: 'Annual Checkup Panel',
        effectiveDateTime: sepDate,
        observationIds: const ['obs-hb'],
        provenance: lal,
      ),
      observations: [
        FhirObservation(
          id: 'obs-hb',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: sepDate,
          valueQuantity: const FhirQuantity(value: 11.2, unit: 'g/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 12.0, unit: 'g/dL'),
              high: FhirQuantity(value: 17.5, unit: 'g/dL'),
            ),
          ],
          provenance: lal,
        ),
      ],
    );
  }

  Widget buildApp() {
    return ProviderScope(
      overrides: [
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
        attachmentStorePortProvider.overrideWithValue(blobStore),
        pdfEnginePortProvider.overrideWithValue(TestPdfEngine()),
        recordsNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 15)),
      ],
      child: const OpenHealthApp(),
    );
  }

  testWidgets(
    'supports Overview latest-report tap, timeline search/filtering, grouped panel detail, retained PDF viewer, and discarded PDF state',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await seedReports();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('latest_report_card_tap')));
      await tester.pumpAndSettle();
      expect(find.text('Report Detail'), findsOneWidget);
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();

      expect(find.text('DECEMBER 2026'), findsOneWidget);
      expect(find.text('NOVEMBER 2026'), findsOneWidget);
      expect(find.text('SEPTEMBER 2026'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('records_search_field')),
        'glucose',
      );
      await tester.pumpAndSettle();
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);
      expect(find.text('Blood Pressure Log Summary'), findsNothing);
      expect(find.textContaining('Matched:'), findsOneWidget);
      expect(find.textContaining('Fasting Glucose'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('records_search_field')),
        'Troponin',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching records'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Blood Pressure Log Summary'), findsOneWidget);

      final deviceChip = find.byKey(
        const ValueKey('records_source_vendor_device'),
      );
      await tester.ensureVisible(deviceChip);
      await tester.pumpAndSettle();
      await tester.tap(deviceChip);
      await tester.pumpAndSettle();
      expect(find.text('Blood Pressure Log Summary'), findsOneWidget);
      expect(find.text('Metabolic & Lipid Panel'), findsNothing);

      final allSourcesChip = find.byKey(const ValueKey('records_source_all'));
      await tester.ensureVisible(allSourcesChip);
      await tester.pumpAndSettle();
      await tester.tap(allSourcesChip);
      await tester.pumpAndSettle();
      final flaggedChip = find.byKey(const ValueKey('records_filter_flagged'));
      await tester.ensureVisible(flaggedChip);
      await tester.pumpAndSettle();
      await tester.tap(flaggedChip);
      await tester.pumpAndSettle();
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);
      expect(find.text('Annual Checkup Panel'), findsOneWidget);
      expect(find.text('Blood Pressure Log Summary'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('report_card_rep-thyrocare')));
      await tester.pumpAndSettle();

      expect(find.text('Blood Sugar & Metabolic'), findsOneWidget);
      expect(find.text('Lipid Profile'), findsOneWidget);
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('Lab label: FBS'), findsOneWidget);
      expect(find.text('High'), findsNWidgets(2));
      expect(find.text('Normal'), findsOneWidget);
      expect(find.byKey(const ValueKey('range_bar_obs-fbs')), findsOneWidget);

      await tester.tap(find.text('Fasting Glucose'));
      await tester.pumpAndSettle();
      expect(find.text('LOINC Code'), findsOneWidget);
      expect(find.text('2345-7'), findsOneWidget);

      final verticalScrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      await tester.scrollUntilVisible(
        find.text('Urine Ketones'),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Expected: Negative'), findsOneWidget);
      expect(find.byKey(const ValueKey('range_bar_obs-ketones')), findsNothing);

      final outOfRangeChip = find.text('Out of Range (2)');
      await tester.scrollUntilVisible(
        outOfRangeChip,
        -250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(outOfRangeChip);
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('LDL Cholesterol'), findsOneWidget);
      expect(find.text('HDL Cholesterol'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('view_original_pdf_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _waitForDecodedImage(tester);
      expect(find.text('Original PDF'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _waitForDecodedImage(tester);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      final lalCard = find.byKey(const ValueKey('report_card_rep-lal'));
      await tester.scrollUntilVisible(
        lalCard,
        250,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(lalCard);
      await tester.pumpAndSettle();

      expect(find.text('Annual Checkup Panel'), findsOneWidget);
      expect(find.text('Complete Blood Count'), findsOneWidget);
      expect(find.text('Low'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discarded_pdf_notice')),
        findsOneWidget,
      );
      expect(find.text('Original PDF not kept'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('view_original_pdf_button')),
        findsNothing,
      );
    },
  );
}

Future<void> _waitForDecodedImage(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (find.byType(RawImage).evaluate().isNotEmpty &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

Future<Uint8List> _buildTwoPagePdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Text('Page 1: Thyrocare FBS 112 mg/dL'),
    ),
  );
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Text('Page 2: Lipid Profile LDL-C 138 mg/dL'),
    ),
  );
  return doc.save();
}
