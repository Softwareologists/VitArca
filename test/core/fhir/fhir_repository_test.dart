import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/drift_fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_fhir_repo_');
    final dbFile = File(p.join(tempDir.path, 'fhir.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'fhir-repo-test-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('aggregates normalized observations across labs and health platform sources while preserving provenance', () async {
    await repository.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Alice',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'OpenHealth',
        ),
      ),
    );
    await repository.savePatient(
      const FhirPatient(
        id: 'p2',
        displayName: 'Bob',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'OpenHealth',
        ),
      ),
    );

    final questProvenance = const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Quest Diagnostics',
    );
    final labCorpProvenance = const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'LabCorp',
    );
    final hcProvenance = const SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Health Connect',
      sourceRecordId: 'hc-123',
    );

    await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-quest',
        patientId: 'p1',
        title: 'Quest Metabolic',
        effectiveDateTime: DateTime.utc(2026, 1, 15),
        observationIds: const ['obs-quest-glu'],
        provenance: questProvenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-quest-glu',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: DateTime.utc(2026, 1, 15),
          valueQuantity: const FhirQuantity(value: 90, unit: 'mg/dL'),
          provenance: questProvenance,
        ),
      ],
    );

    await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-labcorp',
        patientId: 'p1',
        title: 'LabCorp Followup',
        effectiveDateTime: DateTime.utc(2026, 3, 20),
        observationIds: const ['obs-lc-glu'],
        provenance: labCorpProvenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-lc-glu',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 3, 20),
          valueQuantity: const FhirQuantity(value: 6.1, unit: 'mmol/L'),
          provenance: labCorpProvenance,
        ),
      ],
    );

    await repository.saveStandaloneObservation(
      FhirObservation(
        id: 'obs-hc-glu',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Blood Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 10),
        valueQuantity: const FhirQuantity(value: 95, unit: 'mg/dL'),
        category: 'vital-signs',
        provenance: hcProvenance,
      ),
    );

    await repository.saveStandaloneObservation(
      FhirObservation(
        id: 'obs-p2-glu',
        patientId: 'p2',
        code: const FhirCodeableConcept(text: 'Fasting Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 11),
        valueQuantity: const FhirQuantity(value: 85, unit: 'mg/dL'),
        provenance: hcProvenance,
      ),
    );

    final seriesResult = await repository.getObservationsByCanonicalCode(
      profileId: 'p1',
      canonicalCode: '2345-7',
    );
    expect(seriesResult, isA<Success<List<IndexedObservation>>>());
    final series = (seriesResult as Success<List<IndexedObservation>>).value;

    expect(series, hasLength(3));
    expect(series[0].observation.id, equals('obs-quest-glu'));
    expect(series[0].normalizedValue, closeTo(90.0, 0.01));
    expect(
      series[0].observation.provenance.sourceName,
      equals('Quest Diagnostics'),
    );

    expect(series[1].observation.id, equals('obs-hc-glu'));
    expect(series[1].normalizedValue, closeTo(95.0, 0.01));
    expect(
      series[1].observation.provenance.sourceType,
      equals(RecordSourceType.healthConnect),
    );

    expect(series[2].observation.id, equals('obs-lc-glu'));
    expect(series[2].normalizedValue, closeTo(109.91, 0.1));
    expect(series[2].interpretation, equals(ObservationInterpretation.high));
    expect(series[2].observation.provenance.sourceName, equals('LabCorp'));

    final bundleResult = await repository.exportProfileBundle('p1');
    expect(bundleResult, isA<Success<FhirBundle>>());
    final bundle = (bundleResult as Success<FhirBundle>).value;
    expect(bundle.entries.whereType<FhirPatient>(), hasLength(1));
    expect(bundle.entries.whereType<FhirDiagnosticReport>(), hasLength(2));
    expect(bundle.entries.whereType<FhirObservation>(), hasLength(3));
    expect(bundle.entries.any((e) => e.id == 'obs-p2-glu'), isFalse);

    final roundTripped = FhirBundle.fromJson(bundle.toJson());
    expect(roundTripped, isA<Success<FhirBundle>>());
    expect((roundTripped as Success<FhirBundle>).value, equals(bundle));
  });

  test('rolls back saveDiagnosticReport transaction when profile foreign key is missing', () async {
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Missing Profile Lab',
    );

    final result = await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-orphan',
        patientId: 'nonexistent-profile',
        title: 'Orphan Panel',
        effectiveDateTime: DateTime.utc(2026, 4, 1),
        observationIds: const ['obs-orphan'],
        provenance: provenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-orphan',
          patientId: 'nonexistent-profile',
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: DateTime.utc(2026, 4, 1),
          valueQuantity: const FhirQuantity(value: 14.0, unit: 'g/dL'),
          provenance: provenance,
        ),
      ],
    );

    expect(result, isA<Failure<void>>());
    expect((result as Failure<void>).error, isA<StorageFailure>());
    expect(await db.select(db.reports).get(), isEmpty);
    expect(await db.select(db.observationsIndex).get(), isEmpty);
  });
}
