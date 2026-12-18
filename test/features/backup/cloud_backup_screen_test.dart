import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/app/theme.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/storage/attachment_blob_store.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/data/drift_cloud_backup_settings_store.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_service.dart';
import 'package:vitarca/features/backup/domain/encrypted_backup_service.dart';
import 'package:vitarca/features/backup/domain/fhir_bundle_service.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_controller.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_screen.dart';
import 'package:vitarca/features/profiles/data/drift_profile_repository.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _MemKeyStore implements SecureKeyStore {
  final Map<String, String> _store = {};

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(_store.containsKey(key));

  @override
  Future<Result<void>> delete(String key) async {
    _store.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<String?>> read(String key) async => Success(_store[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    _store[key] = value;
    return const Success(null);
  }
}

class _AlwaysWifiPort implements NetworkStatusPort {
  @override
  Future<Result<NetworkTransport>> currentTransport() async =>
      const Success(NetworkTransport.wifi);
}

class _FakeDriveProvider implements CloudBackupProvider {
  final Map<String, ({CloudBackupSnapshot meta, Uint8List bytes})> snapshots =
      {};
  int _counter = 0;

  @override
  CloudBackupBackend get backend => CloudBackupBackend.googleDrive;

  @override
  Future<Result<bool>> isAvailable() async => const Success(true);

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() async => const Success(
    CloudAccountInfo(
      backend: CloudBackupBackend.googleDrive,
      accountLabel: 'alex@gmail.com',
    ),
  );

  @override
  Future<Result<CloudAccountInfo>> signIn() async => const Success(
    CloudAccountInfo(
      backend: CloudBackupBackend.googleDrive,
      accountLabel: 'alex@gmail.com',
    ),
  );

  @override
  Future<Result<void>> signOut() async => const Success(null);

  @override
  Future<Result<CloudBackupSnapshot>> uploadSnapshot({
    required String fileName,
    required Uint8List encryptedBytes,
    required String sha256,
  }) async {
    _counter += 1;
    final id = 'drive-$_counter';
    final meta = CloudBackupSnapshot(
      id: id,
      fileName: fileName,
      createdAt: DateTime.utc(2026, 6, 1, 10, _counter),
      sizeBytes: encryptedBytes.length,
      sha256: sha256,
      backend: CloudBackupBackend.googleDrive,
    );
    snapshots[id] = (meta: meta, bytes: Uint8List.fromList(encryptedBytes));
    return Success(meta);
  }

  @override
  Future<Result<List<CloudBackupSnapshot>>> listSnapshots() async =>
      Success([for (final item in snapshots.values) item.meta]);

  @override
  Future<Result<Uint8List>> downloadSnapshot(String snapshotId) async =>
      Success(snapshots[snapshotId]!.bytes);

  @override
  Future<Result<void>> deleteSnapshot(String snapshotId) async {
    snapshots.remove(snapshotId);
    return const Success(null);
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftProfileRepository profileRepo;
  late DriftFhirRecordRepository fhirRepo;
  late CloudBackupService cloudService;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_cloud_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'cloud_ui.db')),
        passphrase: 'cloud-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    final bundleService = FhirBundleService(
      fhirRepository: fhirRepo,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
    );
    final encryptedBackupService = EncryptedBackupService(
      fhirBundleService: bundleService,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
      compressionCodec: codec,
      pbkdf2Iterations: 500,
    );
    cloudService = CloudBackupService(
      encryptedBackupService: encryptedBackupService,
      providers: {CloudBackupBackend.googleDrive: _FakeDriveProvider()},
      settingsStore: DriftCloudBackupSettingsStore(db),
      secureKeyStore: _MemKeyStore(),
      networkStatusPort: _AlwaysWifiPort(),
    );

    await profileRepo.createProfile(
      const FhirPatient(
        id: 'p1',
        displayName: 'Alex Rivera',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'VitArca Profile',
        ),
      ),
    );
    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'obs-1',
        patientId: 'p1',
        code: const FhirCodeableConcept(
          coding: [FhirCoding(system: 'http://loinc.org', code: '8867-4')],
          text: 'Heart Rate',
        ),
        effectiveDateTime: DateTime.utc(2026, 6, 1, 9, 0),
        valueQuantity: const FhirQuantity(value: 68, unit: '/min'),
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.healthConnect,
          sourceName: 'Health Connect',
        ),
      ),
    );
  });

  tearDown(() async {
    cloudService.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'connects Google Drive, saves passphrase, uploads snapshot, and restores via passphrase dialog',
    (tester) async {
      var importedCallbackCount = 0;

      await tester.pumpWidget(
        VitArcaProviderScope(
          overrides: [
            cloudBackupServicePortProvider.overrideWithValue(cloudService),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: CloudBackupScreen(
              onDataImported: () async {
                importedCallbackCount += 1;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Connect Google Drive, the only service this platform offers.
      expect(
        find.byKey(const ValueKey('cloud_provider_icloud_drive')),
        findsNothing,
      );
      final driveRow = find.byKey(
        const ValueKey('cloud_provider_google_drive'),
      );
      await tester.tap(
        find.descendant(of: driveRow, matching: find.text('Connect')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Connected Google Drive'), findsOneWidget);

      // Save encryption passphrase.
      await tester.enterText(
        find.byKey(const ValueKey('cloud_passphrase_field')),
        'cloud-pass-9876',
      );
      await tester.enterText(
        find.byKey(const ValueKey('cloud_confirm_passphrase_field')),
        'cloud-pass-9876',
      );
      final savePassBtn = find.byKey(
        const ValueKey('cloud_save_passphrase_button'),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(savePassBtn);
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);

      // Upload encrypted snapshot now.
      final backupNowBtn = find.byKey(
        const ValueKey('cloud_backup_now_button'),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(backupNowBtn);
      await tester.pumpAndSettle();
      expect(find.text('Cloud Snapshots (1)'.toUpperCase()), findsOneWidget);

      // Restore from snapshot via passphrase dialog.
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final restoreBtn = find.widgetWithText(TextButton, 'Restore').first;
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('cloud_restore_passphrase_field')),
        'cloud-pass-9876',
      );
      await tester.tap(
        find.byKey(const ValueKey('cloud_restore_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(importedCallbackCount, 1);
      await tester.drag(find.byType(ListView), const Offset(0, 900));
      await tester.pumpAndSettle();
      expect(find.textContaining('Restored 1 profiles'), findsOneWidget);
    },
  );
}
