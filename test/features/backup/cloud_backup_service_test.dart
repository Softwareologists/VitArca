import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/core/errors/app_failure.dart';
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
import 'package:vitarca/features/backup/data/google_drive_backup_provider.dart';
import 'package:vitarca/features/backup/data/icloud_drive_backup_provider.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_service.dart';
import 'package:vitarca/features/backup/domain/encrypted_backup_service.dart';
import 'package:vitarca/features/backup/domain/fhir_bundle_service.dart';
import 'package:vitarca/features/profiles/data/drift_profile_repository.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _InMemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> _values = {};

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(_values.containsKey(key));

  @override
  Future<Result<void>> delete(String key) async {
    _values.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<String?>> read(String key) async => Success(_values[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    _values[key] = value;
    return const Success(null);
  }
}

class _FakeNetworkStatusPort implements NetworkStatusPort {
  NetworkTransport transport = NetworkTransport.wifi;

  @override
  Future<Result<NetworkTransport>> currentTransport() async =>
      Success(transport);
}

class _FakeCloudBackupProvider implements CloudBackupProvider {
  _FakeCloudBackupProvider({required this.backend, required this._nowProvider});

  @override
  final CloudBackupBackend backend;
  final DateTime Function() _nowProvider;
  bool available = true;
  final String accountLabel = 'maya@example.com';
  bool signedIn = false;

  int _seq = 0;
  final Map<String, ({CloudBackupSnapshot meta, Uint8List bytes})> storage = {};
  final List<String> deletedIds = [];

  @override
  Future<Result<bool>> isAvailable() async => Success(available);

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() async {
    if (!signedIn) return const Success(null);
    return Success(
      CloudAccountInfo(backend: backend, accountLabel: accountLabel),
    );
  }

  @override
  Future<Result<CloudAccountInfo>> signIn() async {
    signedIn = true;
    return Success(
      CloudAccountInfo(
        backend: backend,
        accountLabel: accountLabel,
        connectedAt: _nowProvider().toUtc(),
      ),
    );
  }

  @override
  Future<Result<void>> signOut() async {
    signedIn = false;
    return const Success(null);
  }

  @override
  Future<Result<CloudBackupSnapshot>> uploadSnapshot({
    required String fileName,
    required Uint8List encryptedBytes,
    required String sha256,
  }) async {
    _seq += 1;
    final id = 'snap-$_seq';
    final meta = CloudBackupSnapshot(
      id: id,
      fileName: fileName,
      createdAt: _nowProvider().toUtc(),
      sizeBytes: encryptedBytes.length,
      sha256: sha256,
      backend: backend,
    );
    storage[id] = (meta: meta, bytes: Uint8List.fromList(encryptedBytes));
    return Success(meta);
  }

  @override
  Future<Result<List<CloudBackupSnapshot>>> listSnapshots() async {
    return Success([for (final entry in storage.values) entry.meta]);
  }

  @override
  Future<Result<Uint8List>> downloadSnapshot(String snapshotId) async {
    final entry = storage[snapshotId];
    if (entry == null) {
      return const Failure(NetworkFailure('Snapshot not found.'));
    }
    return Success(Uint8List.fromList(entry.bytes));
  }

  @override
  Future<Result<void>> deleteSnapshot(String snapshotId) async {
    storage.remove(snapshotId);
    deletedIds.add(snapshotId);
    return const Success(null);
  }
}

class _FakeGoogleAuthPort implements GoogleDriveAuthPort {
  bool available = true;
  String token = 'test-access-token';

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() async => const Success(
    CloudAccountInfo(
      backend: CloudBackupBackend.googleDrive,
      accountLabel: 'maya@gmail.com',
    ),
  );

  @override
  Future<Result<String>> getAccessToken() async => Success(token);

  @override
  Future<Result<bool>> isAvailable() async => Success(available);

  @override
  Future<Result<CloudAccountInfo>> signIn() async => const Success(
    CloudAccountInfo(
      backend: CloudBackupBackend.googleDrive,
      accountLabel: 'maya@gmail.com',
    ),
  );

  @override
  Future<Result<void>> signOut() async => const Success(null);
}

class _CloudHarness {
  _CloudHarness({
    required this.tempDir,
    required this.db,
    required this.attachmentStore,
    required this.fhirRepo,
    required this.profileRepo,
    required this.encryptedBackupService,
    required this.settingsStore,
    required this.keyStore,
    required this.networkPort,
    required this.driveProvider,
    required this.cloudService,
  });

  final Directory tempDir;
  final AppDatabase db;
  final AttachmentBlobStore attachmentStore;
  final DriftFhirRecordRepository fhirRepo;
  final DriftProfileRepository profileRepo;
  final EncryptedBackupService encryptedBackupService;
  final DriftCloudBackupSettingsStore settingsStore;
  final _InMemorySecureKeyStore keyStore;
  final _FakeNetworkStatusPort networkPort;
  final _FakeCloudBackupProvider driveProvider;
  final CloudBackupService cloudService;

  static Future<_CloudHarness> open({
    required DateTime Function() nowProvider,
    Duration debounceDuration = const Duration(milliseconds: 25),
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('vitarca_t15_');
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'cloud_vault.db')),
        passphrase: 'test-vault-passphrase',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    final fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    final profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    final bundleService = FhirBundleService(
      fhirRepository: fhirRepo,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
      nowProvider: nowProvider,
    );
    final encryptedBackupService = EncryptedBackupService(
      fhirBundleService: bundleService,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
      compressionCodec: codec,
      pbkdf2Iterations: 500,
      nowProvider: nowProvider,
    );
    final settingsStore = DriftCloudBackupSettingsStore(
      db,
      nowProvider: nowProvider,
    );
    final keyStore = _InMemorySecureKeyStore();
    final networkPort = _FakeNetworkStatusPort();
    final driveProvider = _FakeCloudBackupProvider(
      backend: CloudBackupBackend.googleDrive,
      nowProvider: nowProvider,
    );
    final cloudService = CloudBackupService(
      encryptedBackupService: encryptedBackupService,
      providers: {CloudBackupBackend.googleDrive: driveProvider},
      settingsStore: settingsStore,
      secureKeyStore: keyStore,
      networkStatusPort: networkPort,
      debounceDuration: debounceDuration,
      nowProvider: nowProvider,
    );
    return _CloudHarness(
      tempDir: tempDir,
      db: db,
      attachmentStore: attachmentStore,
      fhirRepo: fhirRepo,
      profileRepo: profileRepo,
      encryptedBackupService: encryptedBackupService,
      settingsStore: settingsStore,
      keyStore: keyStore,
      networkPort: networkPort,
      driveProvider: driveProvider,
      cloudService: cloudService,
    );
  }

  Future<void> seedPatientWithReport({
    String patientId = 'patient-maya',
    String displayName = 'Maya Lin',
  }) async {
    await profileRepo.createProfile(
      FhirPatient(
        id: patientId,
        displayName: displayName,
        birthDate: '1991-04-12',
        gender: 'female',
        relationship: 'self',
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'VitArca Profile',
        ),
      ),
    );
    await profileRepo.setActiveProfileId(patientId);

    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\nMaya-Lab-PDF'));
    final stored = (await attachmentStore.put(
      bytes: pdfBytes,
      mimeType: 'application/pdf',
    ) as Success<StoredAttachmentMeta>).value;

    final report = FhirDiagnosticReport(
      id: 'rep-1',
      patientId: patientId,
      title: 'Annual Wellness Panel',
      effectiveDateTime: DateTime.utc(2026, 3, 1, 9, 0),
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      ),
      attachmentSha256: stored.sha256,
      observationIds: const ['obs-glu'],
    );
    final obs = FhirObservation(
      id: 'obs-glu',
      patientId: patientId,
      reportId: 'rep-1',
      code: const FhirCodeableConcept(
        coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
        text: 'Fasting Glucose',
      ),
      effectiveDateTime: DateTime.utc(2026, 3, 1, 9, 0),
      valueQuantity: const FhirQuantity(value: 96, unit: 'mg/dL'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 70, unit: 'mg/dL'),
          high: FhirQuantity(value: 99, unit: 'mg/dL'),
        ),
      ],
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      ),
    );
    await fhirRepo.saveDiagnosticReport(report: report, observations: [obs]);
  }

  Future<void> dispose() async {
    cloudService.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    registerHostSqlCipher();
  });

  group('CloudBackupService zero-knowledge backup & restore', () {
    test('uploads only VABK-encrypted payloads with zero plaintext leakage and restores cleanly after wipe', () async {
      final now = DateTime.utc(2026, 5, 10, 12, 0, 0);
      final source = await _CloudHarness.open(nowProvider: () => now);
      final target = await _CloudHarness.open(nowProvider: () => now);
      addTearDown(() async {
        await source.dispose();
        await target.dispose();
      });

      await source.seedPatientWithReport();

      final connectResult = await source.cloudService.connectBackend(
        CloudBackupBackend.googleDrive,
      );
      expect(connectResult, isA<Success<CloudAccountInfo>>());

      final passResult = await source.cloudService.setPassphrase(
        'zero-knowledge-key-99',
      );
      expect(passResult, isA<Success<void>>());

      final backupResult = await source.cloudService.backupNow();
      expect(backupResult, isA<Success<CloudBackupRunSummary>>());
      final runSummary = (backupResult as Success<CloudBackupRunSummary>).value;

      final uploadedEntry =
          source.driveProvider.storage[runSummary.snapshot.id];
      expect(uploadedEntry, isNotNull);
      final uploadedBytes = uploadedEntry!.bytes;

      // Verify VABK header framing and absence of plaintext health identifiers.
      expect(utf8.decode(uploadedBytes.sublist(0, 4)), 'VABK');
      expect(
        source.encryptedBackupService.inspectHeader(uploadedBytes),
        isA<Success<BackupArchiveHeader>>(),
      );
      final latin = String.fromCharCodes(uploadedBytes);
      expect(latin, isNot(contains('Maya Lin')));
      expect(latin, isNot(contains('Quest Diagnostics')));
      expect(latin, isNot(contains('Fasting Glucose')));

      // Restore into an empty vault (target) using the fake cloud storage.
      target.driveProvider.storage[runSummary.snapshot.id] = uploadedEntry;

      final wrongPass = await target.cloudService.restoreSnapshot(
        snapshot: runSummary.snapshot,
        passphrase: 'wrong-passphrase-123',
      );
      expect(wrongPass, isA<Failure<BackupRestoreSummary>>());
      expect(
        (wrongPass as Failure<BackupRestoreSummary>).error,
        isA<AuthFailure>(),
      );

      final restoreOk = await target.cloudService.restoreSnapshot(
        snapshot: runSummary.snapshot,
        passphrase: 'zero-knowledge-key-99',
        mode: BackupRestoreMode.replaceAll,
      );
      expect(restoreOk, isA<Success<BackupRestoreSummary>>());
      final summary = (restoreOk as Success<BackupRestoreSummary>).value;
      expect(summary.profilesImported, 1);
      expect(summary.reportsImported, 1);
      expect(summary.observationsImported, 1);
      expect(summary.attachmentsRestored, 1);

      final restoredReports = await target.fhirRepo.listReportsForProfile(
        'patient-maya',
      );
      expect(
        (restoredReports as Success<List<FhirDiagnosticReport>>).value.length,
        1,
      );
      final sha = restoredReports.value.first.attachmentSha256!;
      final pdfRead = await target.attachmentStore.get(sha);
      expect(
        utf8.decode((pdfRead as Success<Uint8List>).value),
        contains('Maya-Lab-PDF'),
      );
    });

    test('rejects tampered cloud bytes via SHA-256 verification without mutating existing records', () async {
      final now = DateTime.utc(2026, 5, 10, 12, 0, 0);
      final harness = await _CloudHarness.open(nowProvider: () => now);
      addTearDown(harness.dispose);

      await harness.seedPatientWithReport();
      await harness.cloudService.connectBackend(CloudBackupBackend.googleDrive);
      await harness.cloudService.setPassphrase('valid-passphrase-1');
      final run =
          (await harness.cloudService.backupNow()
                  as Success<CloudBackupRunSummary>)
              .value;

      // Corrupt a byte inside the ciphertext in cloud storage.
      final stored = harness.driveProvider.storage[run.snapshot.id]!;
      final corrupted = Uint8List.fromList(stored.bytes);
      corrupted[corrupted.length - 20] ^= 0xFF;
      harness.driveProvider.storage[run.snapshot.id] = (
        meta: stored.meta,
        bytes: corrupted,
      );

      final tamperedResult = await harness.cloudService.restoreSnapshot(
        snapshot: run.snapshot,
        passphrase: 'valid-passphrase-1',
        mode: BackupRestoreMode.replaceAll,
      );
      expect(tamperedResult, isA<Failure<BackupRestoreSummary>>());
      expect(
        (tamperedResult as Failure<BackupRestoreSummary>).error,
        isA<ValidationFailure>(),
      );

      // Existing data must remain completely untouched.
      final reportsAfter = await harness.fhirRepo.listReportsForProfile(
        'patient-maya',
      );
      expect(
        (reportsAfter as Success<List<FhirDiagnosticReport>>).value.length,
        1,
      );
    });

    test(
      'enforces rolling retention pruning and deletes oldest snapshots',
      () async {
        var now = DateTime.utc(2026, 5, 1, 8, 0, 0);
        final harness = await _CloudHarness.open(nowProvider: () => now);
        addTearDown(harness.dispose);

        await harness.seedPatientWithReport();
        await harness.cloudService.connectBackend(
          CloudBackupBackend.googleDrive,
        );
        await harness.cloudService.setPassphrase('retention-pass-123');
        final currentSettings =
            (await harness.cloudService.loadSettings()
                    as Success<CloudBackupSettings>)
                .value;
        await harness.cloudService.updateSettings(
          currentSettings.copyWith(retentionCount: 3),
        );

        final uploadedIds = <String>[];
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(hours: 6));
          final res =
              (await harness.cloudService.backupNow()
                      as Success<CloudBackupRunSummary>)
                  .value;
          uploadedIds.add(res.snapshot.id);
        }

        final remaining =
            (await harness.cloudService.listSnapshots()
                    as Success<List<CloudBackupSnapshot>>)
                .value;
        expect(remaining.length, 3);
        expect(remaining.map((s) => s.id).toList(), [
          uploadedIds[4],
          uploadedIds[3],
          uploadedIds[2],
        ]);
        expect(
          harness.driveProvider.deletedIds,
          containsAll([uploadedIds[0], uploadedIds[1]]),
        );
      },
    );

    test('enforces Wi-Fi-only policy, schedule interval gating, and debounced auto-backup', () async {
      var now = DateTime.utc(2026, 6, 1, 10, 0, 0);
      final harness = await _CloudHarness.open(
        nowProvider: () => now,
        debounceDuration: const Duration(milliseconds: 20),
      );
      addTearDown(harness.dispose);

      await harness.seedPatientWithReport();
      await harness.cloudService.connectBackend(CloudBackupBackend.googleDrive);
      await harness.cloudService.setPassphrase('schedule-pass-123');

      final settings =
          (await harness.cloudService.loadSettings()
                  as Success<CloudBackupSettings>)
              .value;
      await harness.cloudService.updateSettings(
        settings.copyWith(
          autoBackupEnabled: true,
          schedule: CloudBackupSchedule.daily,
          wifiOnly: true,
        ),
      );

      // Cellular blocks auto-backup when wifiOnly is true.
      harness.networkPort.transport = NetworkTransport.cellular;
      final cellularRun =
          (await harness.cloudService.runScheduledBackupIfDue()
                  as Success<CloudAutoBackupResult>)
              .value;
      expect(cellularRun.status, CloudAutoBackupStatus.skippedWifiRequired);
      expect(harness.driveProvider.storage, isEmpty);

      // Wi-Fi succeeds.
      harness.networkPort.transport = NetworkTransport.wifi;
      final wifiRun =
          (await harness.cloudService.runScheduledBackupIfDue()
                  as Success<CloudAutoBackupResult>)
              .value;
      expect(wifiRun.status, CloudAutoBackupStatus.uploaded);
      expect(harness.driveProvider.storage.length, 1);

      // Immediate re-run is skipped as not due (within 24h daily window).
      now = now.add(const Duration(hours: 2));
      final tooSoon =
          (await harness.cloudService.runScheduledBackupIfDue()
                  as Success<CloudAutoBackupResult>)
              .value;
      expect(tooSoon.status, CloudAutoBackupStatus.skippedNotDue);
      expect(harness.driveProvider.storage.length, 1);

      // Debounced calls coalesce into a single upload.
      var completedCount = 0;
      CloudAutoBackupResult? debouncedResult;
      harness.cloudService.scheduleDebouncedBackup(
        onComplete: (res) {
          completedCount += 1;
          debouncedResult = (res as Success<CloudAutoBackupResult>).value;
        },
      );
      harness.cloudService.scheduleDebouncedBackup(
        onComplete: (res) {
          completedCount += 1;
          debouncedResult = (res as Success<CloudAutoBackupResult>).value;
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(completedCount, 1);
      expect(debouncedResult?.status, CloudAutoBackupStatus.uploaded);
      expect(harness.driveProvider.storage.length, 2);
    });
  });

  group('Cloud provider adapters', () {
    test('GoogleDriveBackupProvider targets appDataFolder and maps 401 to AuthFailure', () async {
      final authPort = _FakeGoogleAuthPort();
      final capturedRequests = <http.BaseRequest>[];
      final payload = Uint8List.fromList([0x56, 0x41, 0x42, 0x4b, 1, 2, 3]);
      final expectedSha = sha256.convert(payload).toString();
      var nextStatusCode = 200;

      final mockClient = MockClient((request) async {
        capturedRequests.add(request);
        if (nextStatusCode == 401) {
          return http.Response('{"error":"unauthorized"}', 401);
        }
        if (request.method == 'POST' &&
            request.url.path.contains('/upload/drive/v3/files')) {
          return http.Response(
            jsonEncode({
              'id': 'drive-file-1',
              'name': 'vitarca-cloud-test.vabackup',
              'size': '${payload.length}',
              'createdTime': '2026-06-01T12:00:00Z',
              'appProperties': {'vitarca_sha256': expectedSha},
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode({
              'files': [
                {
                  'id': 'drive-file-1',
                  'name': 'vitarca-cloud-test.vabackup',
                  'size': '${payload.length}',
                  'createdTime': '2026-06-01T12:00:00Z',
                  'appProperties': {'vitarca_sha256': expectedSha},
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.queryParameters['alt'] == 'media') {
          return http.Response.bytes(payload, 200);
        }
        if (request.method == 'DELETE') {
          return http.Response('', 204);
        }
        return http.Response('unexpected request', 500);
      });

      final provider = GoogleDriveBackupProvider(
        authPort: authPort,
        httpClient: mockClient,
      );

      final uploadRes = await provider.uploadSnapshot(
        fileName: 'vitarca-cloud-test.vabackup',
        encryptedBytes: payload,
        sha256: expectedSha,
      );
      expect(uploadRes, isA<Success<CloudBackupSnapshot>>());
      expect(
        utf8.decode(
          (capturedRequests.first as http.Request).bodyBytes,
          allowMalformed: true,
        ),
        contains('"parents":["appDataFolder"]'),
      );

      final listRes = await provider.listSnapshots();
      expect(
        (listRes as Success<List<CloudBackupSnapshot>>).value.single.id,
        'drive-file-1',
      );

      final downloadRes = await provider.downloadSnapshot('drive-file-1');
      expect((downloadRes as Success<Uint8List>).value, payload);

      final deleteRes = await provider.deleteSnapshot('drive-file-1');
      expect(deleteRes, isA<Success<void>>());

      nextStatusCode = 401;
      final unauthRes = await provider.listSnapshots();
      expect(
        (unauthRes as Failure<List<CloudBackupSnapshot>>).error,
        isA<AuthFailure>(),
      );
    });

    test('ICloudDriveBackupProvider handles MissingPluginException gracefully and maps MethodChannel responses', () async {
      const channel = MethodChannel('test.vitarca/icloud_backup');
      final provider = ICloudDriveBackupProvider(channel: channel);

      final missingAvail = await provider.isAvailable();
      expect((missingAvail as Success<bool>).value, isFalse);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'icloudIsAvailable':
            return true;
          case 'icloudSignIn':
            return {'accountLabel': 'iCloud Drive'};
          case 'icloudUploadSnapshot':
            final args = call.arguments as Map<Object?, Object?>;
            return {
              'id': 'icloud-1',
              'fileName': args['fileName'],
              'sizeBytes': (args['encryptedBytes'] as Uint8List).length,
              'createdAt': '2026-06-01T12:00:00Z',
              'sha256': args['sha256'],
            };
          case 'icloudListSnapshots':
            return [
              {
                'id': 'icloud-1',
                'fileName': 'vitarca-cloud.vabackup',
                'sizeBytes': 128,
                'createdAt': '2026-06-01T12:00:00Z',
                'sha256': 'abc',
              },
            ];
          case 'icloudDownloadSnapshot':
            return Uint8List.fromList([0x56, 0x41, 0x42, 0x4b]);
          case 'icloudDeleteSnapshot':
            return null;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      expect((await provider.isAvailable() as Success<bool>).value, isTrue);
      expect(
        (await provider.signIn() as Success<CloudAccountInfo>)
            .value
            .accountLabel,
        'iCloud Drive',
      );
      final listRes =
          (await provider.listSnapshots() as Success<List<CloudBackupSnapshot>>)
              .value;
      expect(listRes.single.backend, CloudBackupBackend.icloudDrive);
      final bytes = (await provider.downloadSnapshot(
        'icloud-1',
      ) as Success<Uint8List>).value;
      expect(bytes, Uint8List.fromList([0x56, 0x41, 0x42, 0x4b]));
    });
  });
}
