import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/security/aes_256_gcm.dart';
import 'package:phr/core/security/pbkdf2.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/visit_prep/data/drift_visit_prep_repository.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _FailingImportBundleService extends FhirBundleService {
  _FailingImportBundleService({
    required super.fhirRepository,
    required super.profileRepository,
    required super.attachmentStore,
  });

  @override
  Future<Result<BackupRestoreSummary>> importBundle(
    FhirBundle bundle, {
    BackupRestoreMode mode = BackupRestoreMode.mergeKeepExisting,
    String? targetProfileId,
  }) async => const Failure(StorageFailure('simulated import failure'));
}

class _FailingVisitRepository implements VisitPrepRepository {
  @override
  Future<Result<void>> save(VisitPrep visit) async =>
      const Failure(StorageFailure('simulated visit failure'));

  @override
  Future<Result<List<VisitPrep>>> listForProfile(String profileId) async =>
      const Success([]);

  @override
  Future<Result<VisitPrep?>> lastPrepared(
    String profileId, {
    required DateTime today,
  }) async => const Success(null);
}

class _VaultHarness {
  _VaultHarness({
    required this.tempDir,
    required this.db,
    required this.codec,
    required this.attachmentStore,
    required this.fhirRepo,
    required this.profileRepo,
    required this.bundleService,
    required this.backupService,
    required this.matchRules,
    required this.visits,
  });

  final Directory tempDir;
  final AppDatabase db;
  final HostZstdCompressionCodec codec;
  final AttachmentBlobStore attachmentStore;
  final DriftFhirRecordRepository fhirRepo;
  final DriftProfileRepository profileRepo;
  final FhirBundleService bundleService;
  final EncryptedBackupService backupService;
  final MatchRuleService matchRules;
  final DriftVisitPrepRepository visits;

  static Future<_VaultHarness> open({DateTime Function()? nowProvider}) async {
    final tempDir = await Directory.systemTemp.createTemp('phr_t14_');
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'vault.db')),
        passphrase: 'test-vault-passphrase',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    final normalizer = MetricNormalizer();
    final fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    final matchRules = MatchRuleService(
      repository: MatchRuleRepository(db),
      normalizer: normalizer,
      reindex: fhirRepo.reindexObservationsFromFhirBlobs,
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
    final visits = DriftVisitPrepRepository(db);
    final backupService = EncryptedBackupService(
      fhirBundleService: bundleService,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
      compressionCodec: codec,
      matchRules: matchRules,
      visits: visits,
      pbkdf2Iterations: 500,
      nowProvider: nowProvider,
    );
    return _VaultHarness(
      visits: visits,
      tempDir: tempDir,
      db: db,
      codec: codec,
      attachmentStore: attachmentStore,
      fhirRepo: fhirRepo,
      profileRepo: profileRepo,
      bundleService: bundleService,
      backupService: backupService,
      matchRules: matchRules,
    );
  }

  Future<void> dispose() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<({String pdfSha, Uint8List pdfBytes})> _seedSampleVault(
  _VaultHarness vault,
) async {
  const patient1 = FhirPatient(
    id: 'patient-priya',
    displayName: 'Priya Sharma',
    birthDate: '1990-03-14',
    gender: 'female',
    relationship: 'self',
    provenance: SourceProvenance(
      sourceType: RecordSourceType.manual,
      sourceName: '${Brand.name} Profile',
    ),
  );
  const patient2 = FhirPatient(
    id: 'patient-aarav',
    displayName: 'Aarav Sharma',
    birthDate: '2016-09-21',
    gender: 'male',
    relationship: 'child',
    provenance: SourceProvenance(
      sourceType: RecordSourceType.manual,
      sourceName: '${Brand.name} Profile',
    ),
  );
  await vault.profileRepo.createProfile(patient1);
  await vault.profileRepo.createProfile(patient2);
  await vault.profileRepo.setActiveProfileId(patient2.id);

  final pdfBytes = Uint8List.fromList(
    utf8.encode('%PDF-1.4\n% Sample Quest Lab Report\n1 0 obj <<>> endobj\n'),
  );
  final storedMeta = (await vault.attachmentStore.put(
    bytes: pdfBytes,
    mimeType: 'application/pdf',
  ) as Success<StoredAttachmentMeta>).value;

  const labProv = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Quest Diagnostics',
  );

  final oldReport = FhirDiagnosticReport(
    id: 'rep-old',
    patientId: patient1.id,
    title: 'Annual Metabolic 2024',
    effectiveDateTime: DateTime.utc(2024, 6, 1, 9, 0),
    observationIds: const ['obs-old-glu'],
    provenance: labProv,
  );
  final oldObs = FhirObservation(
    id: 'obs-old-glu',
    patientId: patient1.id,
    reportId: 'rep-old',
    code: const FhirCodeableConcept(
      coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
      text: 'Glucose',
    ),
    effectiveDateTime: DateTime.utc(2024, 6, 1, 9, 0),
    valueQuantity: const FhirQuantity(value: 92, unit: 'mg/dL'),
    referenceRange: const [
      FhirReferenceRange(
        low: FhirQuantity(value: 70, unit: 'mg/dL'),
        high: FhirQuantity(value: 99, unit: 'mg/dL'),
      ),
    ],
    interpretation: ObservationInterpretation.normal,
    provenance: labProv,
  );
  await vault.fhirRepo.saveDiagnosticReport(
    report: oldReport,
    observations: [oldObs],
  );

  final recentReport = FhirDiagnosticReport(
    id: 'rep-recent',
    patientId: patient1.id,
    title: 'Lipid & Sugar Panel',
    effectiveDateTime: DateTime.utc(2026, 10, 15, 8, 30),
    observationIds: const ['obs-recent-glu', 'obs-recent-ldl'],
    attachmentSha256: storedMeta.sha256,
    provenance: labProv,
  );
  final recentGlu = FhirObservation(
    id: 'obs-recent-glu',
    patientId: patient1.id,
    reportId: 'rep-recent',
    code: const FhirCodeableConcept(
      coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
      text: 'Fasting Glucose',
    ),
    effectiveDateTime: DateTime.utc(2026, 10, 15, 8, 30),
    valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
    referenceRange: const [
      FhirReferenceRange(
        low: FhirQuantity(value: 70, unit: 'mg/dL'),
        high: FhirQuantity(value: 99, unit: 'mg/dL'),
      ),
    ],
    interpretation: ObservationInterpretation.high,
    provenance: labProv,
  );
  final recentLdl = FhirObservation(
    id: 'obs-recent-ldl',
    patientId: patient1.id,
    reportId: 'rep-recent',
    code: const FhirCodeableConcept(
      coding: [FhirCoding(system: 'http://loinc.org', code: '2089-1')],
      text: 'LDL Cholesterol',
    ),
    effectiveDateTime: DateTime.utc(2026, 10, 15, 8, 30),
    valueQuantity: const FhirQuantity(value: 118, unit: 'mg/dL'),
    interpretation: ObservationInterpretation.normal,
    provenance: labProv,
  );
  await vault.fhirRepo.saveDiagnosticReport(
    report: recentReport,
    observations: [recentGlu, recentLdl],
  );

  final childReport = FhirDiagnosticReport(
    id: 'rep-child',
    patientId: patient2.id,
    title: 'Pediatric CBC',
    effectiveDateTime: DateTime.utc(2026, 11, 2, 10, 0),
    observationIds: const ['obs-child-hb'],
    provenance: labProv,
  );
  final childHb = FhirObservation(
    id: 'obs-child-hb',
    patientId: patient2.id,
    reportId: 'rep-child',
    code: const FhirCodeableConcept(
      coding: [FhirCoding(system: 'http://loinc.org', code: '718-7')],
      text: 'Hemoglobin',
    ),
    effectiveDateTime: DateTime.utc(2026, 11, 2, 10, 0),
    valueQuantity: const FhirQuantity(value: 12.6, unit: 'g/dL'),
    interpretation: ObservationInterpretation.normal,
    provenance: labProv,
  );
  await vault.fhirRepo.saveDiagnosticReport(
    report: childReport,
    observations: [childHb],
  );

  return (pdfSha: storedMeta.sha256, pdfBytes: pdfBytes);
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  group('FHIR R4 Bundle export and import', () {
    test('exports valid FHIR R4 Bundle with scope filtering and DocumentReference metadata', () async {
      final fixedNow = DateTime.utc(2026, 12, 1);
      final vault = await _VaultHarness.open(nowProvider: () => fixedNow);
      addTearDown(vault.dispose);

      final seeded = await _seedSampleVault(vault);

      final allResult = await vault.bundleService.exportProfileBundle(
        profileId: 'patient-priya',
        scope: ExportScope.allRecords,
      );
      expect(allResult, isA<Success<FhirBundle>>());
      final allBundle = (allResult as Success<FhirBundle>).value;
      final allJson = allBundle.toJson();
      expect(allJson['resourceType'], 'Bundle');
      expect(allJson['type'], 'collection');
      expect(allBundle.entries.whereType<FhirPatient>(), hasLength(1));
      expect(allBundle.entries.whereType<FhirDiagnosticReport>(), hasLength(2));
      expect(allBundle.entries.whereType<FhirObservation>(), hasLength(3));
      final docRefs = allBundle.entries
          .whereType<FhirDocumentReference>()
          .toList();
      expect(docRefs, hasLength(1));
      expect(docRefs.single.sha256, seeded.pdfSha);

      final yearResult = await vault.bundleService.exportProfileBundle(
        profileId: 'patient-priya',
        scope: ExportScope.last12Months,
      );
      final yearBundle = (yearResult as Success<FhirBundle>).value;
      expect(
        yearBundle.entries.whereType<FhirDiagnosticReport>().map((r) => r.id),
        ['rep-recent'],
      );
      expect(yearBundle.entries.whereType<FhirObservation>(), hasLength(2));

      final latestResult = await vault.bundleService.exportProfileBundle(
        profileId: 'patient-priya',
        scope: ExportScope.latestSummary,
      );
      final latestBundle = (latestResult as Success<FhirBundle>).value;
      expect(
        latestBundle.entries.whereType<FhirDiagnosticReport>().map((r) => r.id),
        ['rep-recent'],
      );
    });

    test('menstrual readings stay out of FHIR exports but survive an encrypted backup restore', () async {
      final vault = await _VaultHarness.open();
      addTearDown(vault.dispose);
      await _seedSampleVault(vault);
      await vault.fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: 'obs-period',
          patientId: 'patient-priya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '8665-2')],
            text: 'Menstrual period',
          ),
          effectiveDateTime: DateTime.utc(2026, 10, 3),
          valueQuantity: const FhirQuantity(value: 1, unit: '{1}'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.healthConnect,
            sourceName: 'Health Connect',
          ),
        ),
      );

      final exported = await vault.bundleService.exportProfileBundle(
        profileId: 'patient-priya',
        scope: ExportScope.allRecords,
      );
      final ids = (exported as Success<FhirBundle>).value.entries
          .whereType<FhirObservation>()
          .map((o) => o.id);
      expect(ids, isNot(contains('obs-period')));
      expect(ids, hasLength(3));

      final backup = await vault.backupService.createEncryptedBackup(
        passphrase: 'correct-horse-battery',
        includeAttachments: false,
      );
      final created = (backup as Success<BackupCreationResult>).value;
      expect(created.observationCount, 5);

      final target = await _VaultHarness.open();
      addTearDown(target.dispose);
      final restored = await target.backupService.restoreEncryptedBackup(
        archiveBytes: created.bytes,
        passphrase: 'correct-horse-battery',
        mode: BackupRestoreMode.replaceAll,
      );
      expect(restored, isA<Success<BackupRestoreSummary>>());
      final back = await target.bundleService.exportProfileBundle(
        profileId: 'patient-priya',
        scope: ExportScope.allRecords,
        includeNonTrend: true,
      );
      expect(
        (back as Success<FhirBundle>).value.entries
            .whereType<FhirObservation>()
            .map((o) => o.id),
        contains('obs-period'),
      );
    });

    test(
      'imports external FHIR R4 Bundle without ${Brand.name} meta and skips duplicates in mergeKeepExisting',
      () async {
        final vault = await _VaultHarness.open();
        addTearDown(vault.dispose);

        final externalJson = jsonEncode({
          'resourceType': 'Bundle',
          'id': 'external-clinic-bundle',
          'type': 'collection',
          'timestamp': '2026-12-10T10:00:00Z',
          'entry': [
            {
              'resource': {
                'resourceType': 'Patient',
                'id': 'ext-patient-1',
                'name': [
                  {'text': 'Meera Nair'},
                ],
                'birthDate': '1985-07-09',
              },
            },
            {
              'resource': {
                'resourceType': 'DiagnosticReport',
                'id': 'ext-report-1',
                'status': 'final',
                'code': {'text': 'Thyroid Panel'},
                'subject': {'reference': 'Patient/ext-patient-1'},
                'effectiveDateTime': '2026-12-09T09:00:00Z',
                'result': [
                  {'reference': 'Observation/ext-obs-1'},
                ],
              },
            },
            {
              'resource': {
                'resourceType': 'Observation',
                'id': 'ext-obs-1',
                'status': 'final',
                'code': {
                  'coding': [
                    {'system': 'http://loinc.org', 'code': '3016-3'},
                  ],
                  'text': 'TSH',
                },
                'subject': {'reference': 'Patient/ext-patient-1'},
                'effectiveDateTime': '2026-12-09T09:00:00Z',
                'valueQuantity': {'value': 2.4, 'unit': 'mIU/L'},
              },
            },
          ],
        });

        final decoded = vault.bundleService.decodeBundleJson(externalJson);
        expect(decoded, isA<Success<FhirBundle>>());
        final bundle = (decoded as Success<FhirBundle>).value;

        final firstImport = await vault.bundleService.importBundle(
          bundle,
          mode: BackupRestoreMode.mergeKeepExisting,
        );
        expect(firstImport, isA<Success<BackupRestoreSummary>>());
        final firstSummary =
            (firstImport as Success<BackupRestoreSummary>).value;
        expect(firstSummary.profilesImported, 1);
        expect(firstSummary.reportsImported, 1);
        expect(firstSummary.observationsImported, 1);

        final secondImport = await vault.bundleService.importBundle(
          bundle,
          mode: BackupRestoreMode.mergeKeepExisting,
        );
        final secondSummary =
            (secondImport as Success<BackupRestoreSummary>).value;
        expect(secondSummary.profilesSkipped, 1);
        expect(secondSummary.reportsSkipped, 1);
        expect(secondSummary.observationsSkipped, 1);
      },
    );
  });

  group('Encrypted .phrbackup archive', () {
    test('wipe-and-restore preserves all profiles, observations, active profile, and PDF attachments', () async {
      final source = await _VaultHarness.open();
      addTearDown(source.dispose);
      final seeded = await _seedSampleVault(source);

      final backupResult = await source.backupService.createEncryptedBackup(
        passphrase: 'correct-horse-battery',
        includeAttachments: true,
      );
      expect(backupResult, isA<Success<BackupCreationResult>>());
      final created = (backupResult as Success<BackupCreationResult>).value;
      expect(created.profileCount, 2);
      expect(created.reportCount, 3);
      expect(created.observationCount, 4);
      expect(created.attachmentCount, 1);

      final header = source.backupService.inspectHeader(created.bytes);
      expect(header, isA<Success<BackupArchiveHeader>>());
      expect(
        (header as Success<BackupArchiveHeader>).value.hasAttachments,
        isTrue,
      );

      // Fresh wiped vault.
      final target = await _VaultHarness.open();
      addTearDown(target.dispose);

      final restoreResult = await target.backupService.restoreEncryptedBackup(
        archiveBytes: created.bytes,
        passphrase: 'correct-horse-battery',
        mode: BackupRestoreMode.replaceAll,
      );
      expect(restoreResult, isA<Success<BackupRestoreSummary>>());
      final summary = (restoreResult as Success<BackupRestoreSummary>).value;
      expect(summary.profilesImported, 2);
      expect(summary.reportsImported, 3);
      expect(summary.observationsImported, 4);
      expect(summary.attachmentsRestored, 1);

      final profiles =
          (await target.profileRepo.listProfiles() as Success<List<dynamic>>)
              .value;
      expect(profiles, hasLength(2));
      final activeId =
          (await target.profileRepo.getActiveProfileId() as Success<String?>)
              .value;
      expect(activeId, 'patient-aarav');

      final restoredPdf = await target.attachmentStore.get(seeded.pdfSha);
      expect(restoredPdf, isA<Success<Uint8List>>());
      expect(
        (restoredPdf as Success<Uint8List>).value,
        equals(seeded.pdfBytes),
      );

      final priyaObs = (await target.fhirRepo.listObservationsForProfile(
        'patient-priya',
      ) as Success<List<dynamic>>).value;
      final aaravObs = (await target.fhirRepo.listObservationsForProfile(
        'patient-aarav',
      ) as Success<List<dynamic>>).value;
      expect(priyaObs, hasLength(3));
      expect(aaravObs, hasLength(1));
    });

    test(
      'visits survive backup and restore but not QR or FHIR export',
      () async {
        final source = await _VaultHarness.open();
        addTearDown(source.dispose);
        await _seedSampleVault(source);
        final visit = VisitPrep(
          id: 'visit-1',
          profileId: 'patient-priya',
          visitDate: DateTime(2026, 6, 14),
          periodStart: DateTime(2025, 12, 14),
          periodEnd: DateTime(2026, 6, 14),
          questions: const [
            VisitQuestion(
              id: 'labChange:718-7:12 Nov 2026',
              kind: QuestionKind.labChange,
              text: 'My hemoglobin went from 12.4 g/dL to 11.2 g/dL.',
            ),
            VisitQuestion(
              id: 'own:1',
              text: 'Is my knee fine?',
              selected: false,
            ),
          ],
          notes: 'Private note about my knee',
        );
        await source.visits.save(visit);

        final created = (await source.backupService.createEncryptedBackup(
          passphrase: 'correct-horse-battery',
        ) as Success<BackupCreationResult>).value;
        final target = await _VaultHarness.open();
        addTearDown(target.dispose);
        await target.backupService.restoreEncryptedBackup(
          archiveBytes: created.bytes,
          passphrase: 'correct-horse-battery',
          mode: BackupRestoreMode.replaceAll,
        );

        expect(
          (await target.visits.listForProfile(
            'patient-priya',
          ) as Success<List<VisitPrep>>).value,
          [visit],
        );

        final bundle = (await source.bundleService.exportProfileBundle(
          profileId: 'patient-priya',
        ) as Success<FhirBundle>).value;
        expect(jsonEncode(bundle.toJson()), isNot(contains('knee')));

        final olderBackup =
            (await EncryptedBackupService(
                      fhirBundleService: source.bundleService,
                      profileRepository: source.profileRepo,
                      attachmentStore: source.attachmentStore,
                      compressionCodec: source.codec,
                      pbkdf2Iterations: 500,
                    ).createEncryptedBackup(passphrase: 'older')
                    as Success<BackupCreationResult>)
                .value;
        final fresh = await _VaultHarness.open();
        addTearDown(fresh.dispose);
        await fresh.backupService.restoreEncryptedBackup(
          archiveBytes: olderBackup.bytes,
          passphrase: 'older',
          mode: BackupRestoreMode.replaceAll,
        );
        expect(
          (await fresh.visits.listForProfile(
            'patient-priya',
          ) as Success<List<VisitPrep>>).value,
          isEmpty,
        );
      },
    );

    test('backup carries test name matches', () async {
      final source = await _VaultHarness.open();
      addTearDown(source.dispose);
      await source.profileRepo.createProfile(
        const FhirPatient(
          id: 'patient-1',
          displayName: 'Priya Sharma',
          birthDate: '1990-03-14',
          gender: 'female',
          relationship: 'self',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: '${Brand.name} Profile',
          ),
        ),
      );
      const provenance = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      );
      final when = DateTime.utc(2026, 10, 15, 8, 30);
      await source.fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-1',
          patientId: 'patient-1',
          title: 'Kidney panel',
          effectiveDateTime: when,
          observationIds: const ['obs-1'],
          provenance: provenance,
        ),
        observations: [
          FhirObservation(
            id: 'obs-1',
            patientId: 'patient-1',
            reportId: 'rep-1',
            code: const FhirCodeableConcept(text: 'Creat Enzymatic'),
            effectiveDateTime: when,
            valueQuantity: const FhirQuantity(value: 0.9, unit: 'mg/dL'),
            provenance: provenance,
          ),
        ],
      );
      await source.matchRules.mergeRules([
        MatchRule(
          id: 'rule-1',
          normalizedLabel: 'creat enzymatic',
          printedLabel: 'Creat Enzymatic',
          specimen: Specimen.blood,
          decision: MatchDecision.accept,
          source: MatchSource.fuzzy,
          createdAt: DateTime.utc(2026, 10, 1),
          targetCode: '2160-0',
          targetName: 'Creatinine',
        ),
      ]);

      final created = (await source.backupService.createEncryptedBackup(
        passphrase: 'correct-horse-battery',
      ) as Success<BackupCreationResult>).value;

      final target = await _VaultHarness.open();
      addTearDown(target.dispose);
      final restored = await target.backupService.restoreEncryptedBackup(
        archiveBytes: created.bytes,
        passphrase: 'correct-horse-battery',
        mode: BackupRestoreMode.replaceAll,
      );
      expect(restored, isA<Success<BackupRestoreSummary>>());

      final rules =
          (await target.matchRules.listRules() as Success<List<MatchRule>>)
              .value;
      expect(rules.map((r) => r.key), ['creat enzymatic|blood']);
      expect(rules.single.printedLabel, 'Creat Enzymatic');
      final indexed = await target.db.select(target.db.observationsIndex).get();
      expect(indexed.map((r) => r.canonicalCode), ['2160-0']);
    });

    test(
      'backup without attachments restores cleanly without SQLite FK errors',
      () async {
        final source = await _VaultHarness.open();
        addTearDown(source.dispose);
        await _seedSampleVault(source);

        final backupResult = await source.backupService.createEncryptedBackup(
          passphrase: 'no-pdf-passphrase',
          includeAttachments: false,
        );
        final created = (backupResult as Success<BackupCreationResult>).value;
        expect(created.attachmentCount, 0);

        final target = await _VaultHarness.open();
        addTearDown(target.dispose);

        final restoreResult = await target.backupService.restoreEncryptedBackup(
          archiveBytes: created.bytes,
          passphrase: 'no-pdf-passphrase',
          mode: BackupRestoreMode.replaceAll,
        );
        expect(restoreResult, isA<Success<BackupRestoreSummary>>());
        final summary = (restoreResult as Success<BackupRestoreSummary>).value;
        expect(summary.reportsImported, 3);
        expect(summary.attachmentsRestored, 0);

        final reportWithObs = await target.fhirRepo.getReportWithObservations(
          'rep-recent',
          profileId: 'patient-priya',
        );
        expect(reportWithObs, isA<Success<ReportWithObservations?>>());
        final loaded =
            (reportWithObs as Success<ReportWithObservations?>).value!;
        expect(loaded.report.attachmentSha256, isNull);
        expect(loaded.observations, hasLength(2));
      },
    );

    test(
      'rejects wrong passphrase and tampered archive bytes cleanly',
      () async {
        final vault = await _VaultHarness.open();
        addTearDown(vault.dispose);
        await _seedSampleVault(vault);

        final created = (await vault.backupService.createEncryptedBackup(
          passphrase: 'right-passphrase',
        ) as Success<BackupCreationResult>).value;

        final target = await _VaultHarness.open();
        addTearDown(target.dispose);

        final wrongPass = await target.backupService.restoreEncryptedBackup(
          archiveBytes: created.bytes,
          passphrase: 'wrong-passphrase',
        );
        expect(wrongPass, isA<Failure<BackupRestoreSummary>>());
        expect((wrongPass as Failure).error, isA<AuthFailure>());

        final tamperedBytes = Uint8List.fromList(created.bytes);
        tamperedBytes[tamperedBytes.length - 1] ^= 0x01;
        final tamperedRestore = await target.backupService
            .restoreEncryptedBackup(
              archiveBytes: tamperedBytes,
              passphrase: 'right-passphrase',
            );
        expect(tamperedRestore, isA<Failure<BackupRestoreSummary>>());
        expect((tamperedRestore as Failure).error, isA<AuthFailure>());

        final badHeaderBytes = Uint8List.fromList(created.bytes)..[0] = 0x00;
        final badHeaderRestore = await target.backupService
            .restoreEncryptedBackup(
              archiveBytes: badHeaderBytes,
              passphrase: 'right-passphrase',
            );
        expect(badHeaderRestore, isA<Failure<BackupRestoreSummary>>());
        expect((badHeaderRestore as Failure).error, isA<ValidationFailure>());
      },
    );

    test(
      'rejects backup with corrupted attachment SHA-256 without mutating vault',
      () async {
        final vault = await _VaultHarness.open();
        addTearDown(vault.dispose);
        await _seedSampleVault(vault);

        final payload = jsonEncode({
          'schemaVersion': 1,
          'createdAt': '2026-12-15T00:00:00Z',
          'bundle': FhirBundle(
            id: 'b-corrupt-att',
            timestamp: DateTime.utc(2026, 12, 15),
            entries: const [
              FhirPatient(
                id: 'patient-corrupt',
                displayName: 'Should Not Persist',
                provenance: SourceProvenance(
                  sourceType: RecordSourceType.manual,
                  sourceName: '${Brand.name} Profile',
                ),
              ),
            ],
          ).toJson(),
          'attachments': [
            {
              'sha256': '0' * 64,
              'mimeType': 'application/pdf',
              'originalSizeBytes': 4,
              'dataBase64': base64Encode([1, 2, 3, 4]),
            },
          ],
        });

        final compressed = (await vault.codec.compress(
          Uint8List.fromList(utf8.encode(payload)),
        ) as Success<Uint8List>).value;

        // Build a valid VABK v1 header matching EncryptedBackupService.
        final header = Uint8List(45);
        header.setRange(0, 4, [0x56, 0x41, 0x42, 0x4b]);
        ByteData.sublistView(header)
          ..setUint16(4, 1, Endian.big)
          ..setUint32(10, 500, Endian.big);
        header[6] = 1;
        header[7] = 1;
        header[8] = 1;
        header[9] = 1;
        header[14] = 16;
        header[31] = 12;
        header[44] = 16;

        final salt = Uint8List.sublistView(header, 15, 31);
        final nonce = Uint8List.sublistView(header, 32, 44);
        final key = pbkdf2HmacSha256(
          password: utf8.encode('vault-pass'),
          salt: salt,
          iterations: 500,
          derivedKeyLength: 32,
        );
        final enc = const Aes256Gcm().encrypt(
          key: key,
          nonce: nonce,
          plaintext: compressed,
          aad: header,
        );
        final archive = Uint8List.fromList([
          ...header,
          ...enc.ciphertext,
          ...enc.tag,
        ]);

        final restore = await vault.backupService.restoreEncryptedBackup(
          archiveBytes: archive,
          passphrase: 'vault-pass',
          mode: BackupRestoreMode.replaceAll,
        );
        expect(restore, isA<Failure<BackupRestoreSummary>>());
        expect((restore as Failure).error, isA<ValidationFailure>());

        // Existing vault data remains untouched.
        final profiles =
            (await vault.profileRepo.listProfiles() as Success<List<dynamic>>)
                .value;
        expect(profiles, hasLength(2));
      },
    );
  });

  test('a replaceAll restore that fails after deleting profiles leaves the vault unchanged', () async {
    final vault = await _VaultHarness.open();
    addTearDown(vault.dispose);
    await _seedSampleVault(vault);
    final created = (await vault.backupService.createEncryptedBackup(
      passphrase: 'vault-pass',
    ) as Success<BackupCreationResult>).value;

    final failing = EncryptedBackupService(
      fhirBundleService: _FailingImportBundleService(
        fhirRepository: vault.fhirRepo,
        profileRepository: vault.profileRepo,
        attachmentStore: vault.attachmentStore,
      ),
      profileRepository: vault.profileRepo,
      attachmentStore: vault.attachmentStore,
      compressionCodec: vault.codec,
      pbkdf2Iterations: 500,
      runInTransaction: vault.db.transaction,
    );
    final restore = await failing.restoreEncryptedBackup(
      archiveBytes: created.bytes,
      passphrase: 'vault-pass',
      mode: BackupRestoreMode.replaceAll,
    );

    expect(restore, isA<Failure<BackupRestoreSummary>>());
    expect((restore as Failure).error, isA<StorageFailure>());
    final profiles =
        (await vault.profileRepo.listProfiles() as Success<List<dynamic>>)
            .value;
    expect(profiles, hasLength(2));
    final exported = await vault.bundleService.exportProfileBundle(
      profileId: 'patient-priya',
      scope: ExportScope.allRecords,
    );
    expect(
      (exported as Success<FhirBundle>).value.entries
          .whereType<FhirObservation>(),
      isNotEmpty,
    );
    expect(
      (await vault.profileRepo.getActiveProfileId() as Success<String?>).value,
      'patient-aarav',
    );
  });

  test('a restore that fails after merging match rules leaves no rule in the rule book', () async {
    final source = await _VaultHarness.open();
    addTearDown(source.dispose);
    await _seedSampleVault(source);
    await source.visits.save(
      VisitPrep(
        id: 'visit-1',
        profileId: 'patient-priya',
        visitDate: DateTime(2026, 6, 14),
        periodStart: DateTime(2025, 12, 14),
        periodEnd: DateTime(2026, 6, 14),
        questions: const [],
        notes: '',
      ),
    );
    await source.matchRules.mergeRules([
      MatchRule(
        id: 'rule-1',
        normalizedLabel: 'creat enzymatic',
        printedLabel: 'Creat Enzymatic',
        specimen: Specimen.blood,
        decision: MatchDecision.accept,
        source: MatchSource.fuzzy,
        createdAt: DateTime.utc(2026, 10, 1),
        targetCode: '2160-0',
        targetName: 'Creatinine',
      ),
    ]);
    final created = (await source.backupService.createEncryptedBackup(
      passphrase: 'vault-pass',
    ) as Success<BackupCreationResult>).value;

    final target = await _VaultHarness.open();
    addTearDown(target.dispose);
    final failing = EncryptedBackupService(
      fhirBundleService: target.bundleService,
      profileRepository: target.profileRepo,
      attachmentStore: target.attachmentStore,
      compressionCodec: target.codec,
      matchRules: target.matchRules,
      visits: _FailingVisitRepository(),
      pbkdf2Iterations: 500,
      runInTransaction: target.db.transaction,
    );
    final restore = await failing.restoreEncryptedBackup(
      archiveBytes: created.bytes,
      passphrase: 'vault-pass',
      mode: BackupRestoreMode.replaceAll,
    );

    expect(restore, isA<Failure<BackupRestoreSummary>>());
    expect(target.matchRules.normalizer.matchRules.rules, isEmpty);
  });
}
