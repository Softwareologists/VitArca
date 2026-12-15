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
import 'package:open_health/features/profiles/data/drift_profile_repository.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/profiles/domain/profile_service.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late ProfileService service;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_profiles_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'profiles.db')),
        passphrase: 'profile-isolation-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    blobStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );
    service = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('FhirPatient round-trips relationship and accentColorHex extensions while staying backward-compatible', () {
    const withExtensions = FhirPatient(
      id: 'p-ext',
      displayName: 'Priya Sharma',
      birthDate: '1974-08-14',
      gender: 'female',
      relationship: 'self',
      accentColorHex: '#1B4D89',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: 'OpenHealth Profile',
      ),
    );

    final decoded = FhirPatient.fromJson(withExtensions.toJson());
    expect(decoded, equals(withExtensions));

    final legacyJson = <String, Object?>{
      'resourceType': 'Patient',
      'id': 'p-legacy',
      'meta': const SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: 'OpenHealth Profile',
      ).toFhirMeta(),
      'name': [
        {'text': 'Legacy User'},
      ],
    };
    final legacy = FhirPatient.fromJson(legacyJson);
    expect(legacy.relationship, isNull);
    expect(legacy.accentColorHex, isNull);
  });

  test('ProfileService validates input and rejects blank names or invalid/future birth dates', () async {
    final blankName = await service.createProfile(
      const ProfileInput(displayName: '   '),
    );
    expect(blankName, isA<Failure<ProfilesSnapshot>>());
    expect(
      (blankName as Failure<ProfilesSnapshot>).error,
      isA<ValidationFailure>(),
    );

    final badFormatDob = await service.createProfile(
      const ProfileInput(displayName: 'Priya', birthDate: '14-08-1974'),
    );
    expect(badFormatDob, isA<Failure<ProfilesSnapshot>>());

    final invalidCalDob = await service.createProfile(
      const ProfileInput(displayName: 'Priya', birthDate: '2020-02-30'),
    );
    expect(invalidCalDob, isA<Failure<ProfilesSnapshot>>());

    final futureDob = await service.createProfile(
      const ProfileInput(displayName: 'Priya', birthDate: '2027-01-01'),
    );
    expect(futureDob, isA<Failure<ProfilesSnapshot>>());
  });

  test('isolates reports, observations, metric series, and bundle exports per profile and rejects cross-profile writes', () async {
    final p1Created = await service.createProfile(
      const ProfileInput(
        displayName: 'Priya Sharma',
        birthDate: '1974-08-14',
        gender: ProfileGender.female,
        relationship: ProfileRelationship.self,
        accentColorHex: '#1B4D89',
      ),
    );
    final p1Id =
        (p1Created as Success<ProfilesSnapshot>).value.profiles.single.id;

    final p2Created = await service.createProfile(
      const ProfileInput(
        displayName: 'Ramesh Sharma',
        birthDate: '1950-03-02',
        gender: ProfileGender.male,
        relationship: ProfileRelationship.parent,
        accentColorHex: '#5B3A8C',
      ),
    );
    final p2Snapshot = (p2Created as Success<ProfilesSnapshot>).value;
    final p2Id = p2Snapshot.profiles
        .firstWhere((p) => p.displayName == 'Ramesh Sharma')
        .id;
    expect(p2Snapshot.activeProfileId, equals(p2Id));

    const priyaLab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo Diagnostics',
    );
    const rameshLab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Quest Diagnostics',
    );

    // Reject saving an observation belonging to Ramesh inside Priya's report.
    final mismatchWrite = await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-mismatch',
        patientId: p1Id,
        title: 'Mismatched Report',
        effectiveDateTime: DateTime.utc(2026, 11, 1),
        observationIds: const ['obs-mismatch'],
        provenance: priyaLab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-mismatch',
          patientId: p2Id,
          code: const FhirCodeableConcept(text: 'TSH'),
          effectiveDateTime: DateTime.utc(2026, 11, 1),
          valueQuantity: const FhirQuantity(value: 2.1, unit: 'mIU/L'),
          provenance: priyaLab,
        ),
      ],
    );
    expect(mismatchWrite, isA<Failure<void>>());
    expect((mismatchWrite as Failure<void>).error, isA<ValidationFailure>());

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-priya-1',
        patientId: p1Id,
        title: 'Priya Lipid Panel',
        effectiveDateTime: DateTime.utc(2026, 11, 14),
        observationIds: const ['obs-priya-ldl', 'obs-priya-tsh'],
        provenance: priyaLab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-priya-ldl',
          patientId: p1Id,
          code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          valueQuantity: const FhirQuantity(value: 142, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(high: FhirQuantity(value: 100, unit: 'mg/dL')),
          ],
          provenance: priyaLab,
        ),
        FhirObservation(
          id: 'obs-priya-tsh',
          patientId: p1Id,
          code: const FhirCodeableConcept(text: 'TSH'),
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          valueQuantity: const FhirQuantity(value: 2.15, unit: 'mIU/L'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 0.4, unit: 'mIU/L'),
              high: FhirQuantity(value: 4.2, unit: 'mIU/L'),
            ),
          ],
          provenance: priyaLab,
        ),
      ],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-ramesh-1',
        patientId: p2Id,
        title: 'Ramesh Glucose Check',
        effectiveDateTime: DateTime.utc(2026, 10, 5),
        observationIds: const ['obs-ramesh-glu'],
        provenance: rameshLab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-ramesh-glu',
          patientId: p2Id,
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 10, 5),
          valueQuantity: const FhirQuantity(value: 88, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          provenance: rameshLab,
        ),
      ],
    );

    final priyaReports = (await fhirRepo.listReportsForProfile(
      p1Id,
    ) as Success<List<FhirDiagnosticReport>>).value;
    final rameshReports = (await fhirRepo.listReportsForProfile(
      p2Id,
    ) as Success<List<FhirDiagnosticReport>>).value;
    expect(priyaReports.map((r) => r.id), equals(['rep-priya-1']));
    expect(rameshReports.map((r) => r.id), equals(['rep-ramesh-1']));

    final priyaMetrics = (await fhirRepo.listMetricSeriesOverviews(
      p1Id,
    ) as Success<List<ProfileMetricOverview>>).value;
    final rameshMetrics = (await fhirRepo.listMetricSeriesOverviews(
      p2Id,
    ) as Success<List<ProfileMetricOverview>>).value;
    expect(
      priyaMetrics.map((m) => m.displayName),
      containsAll(['LDL Cholesterol', 'TSH']),
    );
    expect(priyaMetrics.any((m) => m.displayName.contains('Glucose')), isFalse);
    expect(rameshMetrics, hasLength(1));
    expect(rameshMetrics.single.displayName, contains('Glucose'));

    // Cross-profile report inspection is blocked when profileId is scoped.
    final wrongOwner = (await fhirRepo.getReportWithObservations(
      'rep-priya-1',
      profileId: p2Id,
    ) as Success<ReportWithObservations?>).value;
    expect(wrongOwner, isNull);

    final rightOwner = (await fhirRepo.getReportWithObservations(
      'rep-priya-1',
      profileId: p1Id,
    ) as Success<ReportWithObservations?>).value;
    expect(rightOwner, isNotNull);
    expect(rightOwner!.observations, hasLength(2));

    // Active profile survives fresh reload.
    final reloadedService = ProfileService(repository: profileRepo);
    final reloaded =
        (await reloadedService.loadSnapshot() as Success<ProfilesSnapshot>)
            .value;
    expect(reloaded.activeProfileId, equals(p2Id));

    final priyaBundle =
        (await fhirRepo.exportProfileBundle(p1Id) as Success<FhirBundle>).value;
    expect(priyaBundle.entries.any((e) => e.id == 'rep-ramesh-1'), isFalse);
    expect(priyaBundle.entries.any((e) => e.id == 'obs-ramesh-glu'), isFalse);
    expect(priyaBundle.entries.any((e) => e.id == 'rep-priya-1'), isTrue);
  });

  test('deleting a profile cascades records, prunes orphaned PDFs, keeps shared PDFs, and switches active profile', () async {
    final p1Id = (await service.createProfile(
      const ProfileInput(displayName: 'Priya'),
    ) as Success<ProfilesSnapshot>).value.profiles.single.id;
    final p2Id = (await service.createProfile(
      const ProfileInput(displayName: 'Ramesh'),
    ) as Success<ProfilesSnapshot>).value.activeProfileId!;

    final exclusivePdf = Uint8List.fromList([1, 2, 3, 4, 5]);
    final sharedPdf = Uint8List.fromList([9, 8, 7, 6, 5]);
    final exclusiveSha = (await blobStore.put(
      bytes: exclusivePdf,
      mimeType: 'application/pdf',
    ) as Success<StoredAttachmentMeta>).value.sha256;
    final sharedSha = (await blobStore.put(
      bytes: sharedPdf,
      mimeType: 'application/pdf',
    ) as Success<StoredAttachmentMeta>).value.sha256;

    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Lab A',
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-p2-exclusive',
        patientId: p2Id,
        title: 'Ramesh Exclusive',
        effectiveDateTime: DateTime.utc(2026, 11, 1),
        observationIds: const ['obs-p2-1'],
        attachmentSha256: exclusiveSha,
        provenance: lab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-p2-1',
          patientId: p2Id,
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: DateTime.utc(2026, 11, 1),
          valueQuantity: const FhirQuantity(value: 13.5, unit: 'g/dL'),
          provenance: lab,
        ),
      ],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-p2-shared',
        patientId: p2Id,
        title: 'Ramesh Shared Copy',
        effectiveDateTime: DateTime.utc(2026, 11, 2),
        observationIds: const [],
        attachmentSha256: sharedSha,
        provenance: lab,
      ),
      observations: const [],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-p1-shared',
        patientId: p1Id,
        title: 'Priya Shared Copy',
        effectiveDateTime: DateTime.utc(2026, 11, 2),
        observationIds: const [],
        attachmentSha256: sharedSha,
        provenance: lab,
      ),
      observations: const [],
    );

    // Delete active profile (Ramesh).
    final afterDelete =
        (await service.deleteProfile(p2Id) as Success<ProfilesSnapshot>).value;
    expect(afterDelete.profiles.map((p) => p.id), equals([p1Id]));
    expect(afterDelete.activeProfileId, equals(p1Id));

    // Ramesh's reports & observations are gone.
    expect(
      (await fhirRepo.listReportsForProfile(
        p2Id,
      ) as Success<List<FhirDiagnosticReport>>).value,
      isEmpty,
    );
    expect(
      (await fhirRepo.listObservationsForProfile(
        p2Id,
      ) as Success<List<IndexedObservation>>).value,
      isEmpty,
    );

    // Exclusive attachment was pruned, shared attachment still exists for Priya.
    expect(await blobStore.get(exclusiveSha), isA<Failure<Uint8List>>());
    expect(await blobStore.get(sharedSha), isA<Success<Uint8List>>());

    // Delete the final remaining profile -> activeProfileId becomes null.
    final emptyAfterDelete =
        (await service.deleteProfile(p1Id) as Success<ProfilesSnapshot>).value;
    expect(emptyAfterDelete.profiles, isEmpty);
    expect(emptyAfterDelete.activeProfileId, isNull);
    expect(await blobStore.get(sharedSha), isA<Failure<Uint8List>>());
  });
}
