import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/health_sync/drift_health_sync_state_store.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_sync_orchestrator.dart';
import 'package:vitarca/core/health_sync/health_sync_preferences.dart';
import 'package:vitarca/core/health_sync/health_sync_state_store.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/storage/attachment_blob_store.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/records/domain/report_deletion_service.dart';

import '../../support/fake_health_platform_adapter.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;
  late AttachmentBlobStore attachments;
  late ReportDeletionService service;
  late DriftHealthSyncStateStore syncStore;
  late FakeHealthPlatformAdapter healthAdapter;

  const provenance = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Delete Lab',
  );

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_delete_report_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'delete.db')),
        passphrase: 'delete-report-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    attachments = AttachmentBlobStore(db, HostZstdCompressionCodec());
    syncStore = DriftHealthSyncStateStore(db);
    healthAdapter = FakeHealthPlatformAdapter();
    service = ReportDeletionService(
      recordRepository: repository,
      attachmentStore: attachments,
      platformCopies: (
        orchestrator: HealthSyncOrchestrator(
          registry: HealthDataTypeRegistry.standard(),
          repository: repository,
          store: syncStore,
          preferences: HealthSyncPreferencesRepository(syncStore),
          normalizer: MetricNormalizer(),
        ),
        adapter: healthAdapter,
      ),
    );
    await repository.savePatient(
      const FhirPatient(id: 'pa', displayName: 'A', provenance: provenance),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<String> storePdf() async {
    final stored = await attachments.put(
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 delete report')),
      mimeType: 'application/pdf',
    );
    return (stored as Success<StoredAttachmentMeta>).value.sha256;
  }

  Future<void> saveReport(
    String reportId, {
    String? sha,
    int results = 1,
  }) => repository.saveDiagnosticReport(
    report: FhirDiagnosticReport(
      id: reportId,
      patientId: 'pa',
      title: 'Metabolic Panel',
      effectiveDateTime: DateTime.utc(2026, 5, 2),
      observationIds: [for (var i = 0; i < results; i++) '$reportId-obs-$i'],
      attachmentSha256: sha,
      provenance: provenance,
    ),
    observations: [
      for (var i = 0; i < results; i++)
        FhirObservation(
          id: '$reportId-obs-$i',
          patientId: 'pa',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 5, 2),
          valueQuantity: FhirQuantity(value: 90.0 + i, unit: 'mg/dL'),
          provenance: provenance,
        ),
    ],
  );

  Future<bool> pdfExists(String sha) async {
    final meta = await attachments.getMetadata(sha);
    return (meta as Success<StoredAttachmentMeta?>).value != null;
  }

  test('delete removes the report PDF when no other report uses it', () async {
    final sha = await storePdf();
    await saveReport('rep-1', sha: sha);

    final result = await service.delete(profileId: 'pa', reportId: 'rep-1');

    expect(result, isA<Success<ReportDeletionOutcome>>());
    expect(await pdfExists(sha), isFalse);
  });

  test('delete keeps a PDF that another report still uses', () async {
    final sha = await storePdf();
    await saveReport('rep-1', sha: sha);
    await saveReport('rep-2', sha: sha);

    await service.delete(profileId: 'pa', reportId: 'rep-1');

    expect(await pdfExists(sha), isTrue);
  });

  test('preview names the report and counts its results', () async {
    await saveReport('rep-1', results: 3);

    final result = await service.preview(profileId: 'pa', reportId: 'rep-1');

    final preview = (result as Success<ReportDeletionPreview>).value;
    expect(preview.title, 'Metabolic Panel');
    expect(preview.reportDate, DateTime.utc(2026, 5, 2));
    expect(preview.resultCount, 3);
  });

  Future<void> markExported(List<String> ids) => syncStore.write(
    HealthSyncKeys.exportLedger(
      'pa',
      HealthPlatform.healthConnect,
      'BloodGlucose',
    ),
    jsonEncode(ids),
  );

  test('preview counts the results exported to the health platform', () async {
    await saveReport('rep-1', results: 3);
    await markExported(['rep-1-obs-1']);

    final result = await service.preview(profileId: 'pa', reportId: 'rep-1');

    final preview = (result as Success<ReportDeletionPreview>).value;
    expect(preview.platformCopies, 1);
    expect(preview.platformName, 'Health Connect');
  });

  test(
    'delete reports platform copies it could not remove as queued',
    () async {
      await saveReport('rep-1', results: 2);
      await markExported(['rep-1-obs-0', 'rep-1-obs-1']);
      healthAdapter.failDeletes = true;

      final result = await service.delete(profileId: 'pa', reportId: 'rep-1');

      final outcome = (result as Success<ReportDeletionOutcome>).value;
      expect(outcome.platformCopiesQueued, 2);
      expect(outcome.platformCopiesDeleted, 0);
    },
  );

  test('preview still opens when the export ledger is unreadable', () async {
    await saveReport('rep-1');
    await syncStore.write(
      HealthSyncKeys.exportLedger(
        'pa',
        HealthPlatform.healthConnect,
        'BloodGlucose',
      ),
      'not json',
    );

    final result = await service.preview(profileId: 'pa', reportId: 'rep-1');

    final preview = (result as Success<ReportDeletionPreview>).value;
    expect(preview.platformCopies, 0);
  });
}
