import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/app/app.dart';
import 'package:vitarca/app/app_version.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/storage/attachment_blob_store.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:vitarca/features/parsing/data/drift_layout_template_repository.dart';
import 'package:vitarca/features/parsing/presentation/learned_templates_controller.dart';
import 'package:vitarca/features/profiles/data/drift_profile_repository.dart';
import 'package:vitarca/features/profiles/domain/profile_models.dart';
import 'package:vitarca/features/profiles/domain/profile_service.dart';
import 'package:vitarca/features/profiles/presentation/profiles_controller.dart';
import 'package:path/path.dart' as p;

import '../support/host_sqlcipher.dart';
import '../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_shell_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'shell_ui.db')),
        passphrase: 'shell-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: AttachmentBlobStore(db, codec),
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp() {
    return VitArcaProviderScope(
      overrides: [
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
      ],
      child: const VitArcaApp(),
    );
  }

  testWidgets(
    'routes empty launch to onboarding, creates profile, switches profiles with full isolation, and edits/deletes via Manage Profiles',
    (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Empty launch routes to 1-step onboarding with zero technical jargon.
      expect(find.text('Create Your Profile'), findsOneWidget);
      expect(find.textContaining('SQLCipher'), findsNothing);
      expect(find.textContaining('AES-256'), findsNothing);
      expect(find.textContaining('Zstd'), findsNothing);

      await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
      await tester.tap(find.text('Female'));
      await tester.pumpAndSettle();
      final createButton = find.widgetWithText(FilledButton, 'Create Profile');
      await tester.ensureVisible(createButton);
      await tester.pumpAndSettle();
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      // Lands on Overview with Export button, clickable Active Profile Card, and Import PDF FAB.
      expect(find.text('Overview'), findsWidgets);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Import PDF'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('SQLCipher'), findsNothing);
      expect(find.text('AES-256'), findsNothing);
      expect(find.text('Encrypted on this device'), findsNothing);
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);

      // Seed a second family profile + distinct reports/observations per profile.
      final service = ProfileService(repository: profileRepo);
      final snapshot =
          (await service.loadSnapshot() as Success<ProfilesSnapshot>).value;
      final priyaId = snapshot.profiles.single.id;
      final rameshSnapshot = (await service.createProfile(
        const ProfileInput(
          displayName: 'Ramesh Sharma',
          relationship: ProfileRelationship.parent,
        ),
        makeActive: false,
      ) as Success<ProfilesSnapshot>).value;
      final rameshId = rameshSnapshot.profiles
          .firstWhere((p) => p.displayName == 'Ramesh Sharma')
          .id;

      const apollo = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Apollo Diagnostics',
      );
      const quest = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      );

      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-priya',
          patientId: priyaId,
          title: 'Priya Thyroid Panel',
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          observationIds: const ['obs-priya-ldl'],
          provenance: apollo,
        ),
        observations: [
          FhirObservation(
            id: 'obs-priya-ldl',
            patientId: priyaId,
            code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
            effectiveDateTime: DateTime.utc(2026, 11, 14),
            valueQuantity: const FhirQuantity(value: 142, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(high: FhirQuantity(value: 100, unit: 'mg/dL')),
            ],
            provenance: apollo,
          ),
        ],
      );

      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-ramesh',
          patientId: rameshId,
          title: 'Ramesh Metabolic Panel',
          effectiveDateTime: DateTime.utc(2026, 10, 5),
          observationIds: const ['obs-ramesh-glu'],
          provenance: quest,
        ),
        observations: [
          FhirObservation(
            id: 'obs-ramesh-glu',
            patientId: rameshId,
            code: const FhirCodeableConcept(text: 'Fasting Glucose'),
            effectiveDateTime: DateTime.utc(2026, 10, 5),
            valueQuantity: const FhirQuantity(value: 89, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 70, unit: 'mg/dL'),
                high: FhirQuantity(value: 99, unit: 'mg/dL'),
              ),
            ],
            provenance: quest,
          ),
        ],
      );

      // Re-open app with seeded profiles and verify Priya's isolated data.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsNothing);
      expect(find.text('LDL Cholesterol'), findsOneWidget);

      // Check Records and Trends tabs show only Priya's records/metrics.
      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsNothing);

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('LDL Cholesterol'), findsOneWidget);
      expect(find.text('Fasting Glucose'), findsNothing);

      // Return to Overview and open Export sheet.
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(find.text('Export & Share'), findsOneWidget);
      expect(find.text('Share via Dynamic QR'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Tap Active Profile Card to open Switch Profile sheet and switch to Ramesh.
      await tester.tap(find.text('Priya Sharma'));
      await tester.pumpAndSettle();
      expect(find.text('Switch Profile'), findsOneWidget);
      await tester.tap(find.text('Ramesh Sharma'));
      await tester.pumpAndSettle();

      expect(find.text('Ramesh Sharma'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('Ramesh Metabolic Panel'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('LDL Cholesterol'), findsNothing);

      // Navigate Settings -> Learned Lab Formats -> Back -> Manage Profiles.
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Keep Original PDFs'), findsOneWidget);
      expect(find.text('SQLCipher'), findsNothing);

      await tester.tap(find.text('Learned Lab Formats'));
      await tester.pumpAndSettle();
      expect(find.text('Learned Lab Templates'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Manage Profiles'));
      await tester.pumpAndSettle();
      expect(find.text('Manage Profiles'), findsOneWidget);

      // Edit Ramesh's name.
      final editRameshBtn = find.widgetWithText(OutlinedButton, 'Edit').last;
      await tester.ensureVisible(editRameshBtn);
      await tester.pumpAndSettle();
      await tester.tap(editRameshBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Ramesh K. Sharma',
      );
      final saveChangesBtn = find.widgetWithText(FilledButton, 'Save Changes');
      await tester.ensureVisible(saveChangesBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveChangesBtn);
      await tester.pumpAndSettle();
      expect(find.text('Ramesh K. Sharma'), findsOneWidget);

      // Delete Ramesh K. Sharma with exact count confirmation.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Delete').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Permanently delete Ramesh K. Sharma, 1 report'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Ramesh K. Sharma'), findsNothing);
      expect(find.text('Priya Sharma'), findsOneWidget);

      // Deleting the final profile redirects back to onboarding.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Create Your Profile'), findsOneWidget);
    },
  );

  testWidgets('renders NavigationRail on wide tablet layout', (tester) async {
    tester.view.physicalSize = const Size(840, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('settings shows the LOINC notice', (tester) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    final createButton = find.widgetWithText(FilledButton, 'Create Profile');
    await tester.ensureVisible(createButton);
    await tester.pumpAndSettle();
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final loincRow = find.byKey(const ValueKey('settings_loinc_row'));
    await tester.scrollUntilVisible(
      loincRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(loincRow);
    await tester.pumpAndSettle();
    await tester.tap(loincRow);
    await tester.pumpAndSettle();

    expect(find.textContaining('Regenstrief Institute'), findsOneWidget);
  });

  testWidgets('settings hides cloud backup until it can connect', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    expect(find.text('Manage Profiles'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings_cloud_backup_row')),
      findsNothing,
    );
    expect(find.text('Cloud Backup'), findsNothing);
  });

  testWidgets('settings opens the open source licences page', (tester) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final licencesRow = find.byKey(const ValueKey('settings_licenses_row'));
    await tester.scrollUntilVisible(
      licencesRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(licencesRow);
    await pumpUntilFound(tester, find.text('SQLCipher'));

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text(appVersion), findsOneWidget);
    for (final package in [
      'Android libraries',
      'LOINC',
      'OpenSSL',
      'PDFium',
      'SQLCipher',
    ]) {
      await tester.scrollUntilVisible(
        find.text(package),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(package), findsOneWidget, reason: package);
    }
    final packages = await tester.runAsync(
      () => LicenseRegistry.licenses.expand((e) => e.packages).toSet(),
    );
    expect(
      packages!.contains('Google ML Kit'),
      File('assets/licenses/mlkit.json.gz').existsSync(),
    );

    await tester.tap(find.text('SQLCipher'));
    await pumpUntilFound(tester, find.textContaining('ZETETIC'));
    expect(find.textContaining('ZETETIC'), findsWidgets);
  });
}

/// Pumps frames, letting real asset reads finish between them, until [finder]
/// matches. The licences page loads one entry per frame.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 3000 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}
