import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/utils/result.dart';

void main() {
  test('FhirBundle round-trips Patient, DiagnosticReport, Observations, and DocumentReference with provenance intact', () {
    final labProvenance = const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Quest Diagnostics',
      sourceRecordId: 'quest-98765',
    );
    final healthConnectProvenance = const SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Google Health Connect',
      sourceRecordId: 'hc-step-100',
    );

    const patient = FhirPatient(
      id: 'patient-1',
      displayName: 'Jane Doe',
      birthDate: '1988-05-14',
      gender: 'female',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: '${Brand.name} Profile',
      ),
    );

    final numericObs = FhirObservation(
      id: 'obs-1',
      patientId: 'patient-1',
      reportId: 'rep-1',
      code: const FhirCodeableConcept(
        coding: [
          FhirCoding(
            system: 'http://loinc.org',
            code: '2345-7',
            display: 'Fasting Glucose',
          ),
        ],
        text: 'Fasting Glucose',
      ),
      effectiveDateTime: DateTime.utc(2026, 11, 2, 8, 30),
      valueQuantity: const FhirQuantity(value: 108, unit: 'mg/dL'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 70, unit: 'mg/dL'),
          high: FhirQuantity(value: 99, unit: 'mg/dL'),
        ),
      ],
      interpretation: ObservationInterpretation.high,
      provenance: labProvenance,
    );

    final qualitativeObs = FhirObservation(
      id: 'obs-2',
      patientId: 'patient-1',
      reportId: 'rep-1',
      code: const FhirCodeableConcept(text: 'Urine Ketones'),
      effectiveDateTime: DateTime.utc(2026, 11, 2, 8, 30),
      valueString: 'Negative',
      interpretation: ObservationInterpretation.normal,
      provenance: labProvenance,
    );

    final stepObs = FhirObservation(
      id: 'obs-3',
      patientId: 'patient-1',
      code: const FhirCodeableConcept(
        coding: [FhirCoding(system: 'http://loinc.org', code: '41950-7')],
        text: 'Step Count',
      ),
      effectiveDateTime: DateTime.utc(2026, 11, 3, 23, 59),
      valueQuantity: const FhirQuantity(value: 8420, unit: 'steps'),
      category: 'activity',
      provenance: healthConnectProvenance,
    );

    final report = FhirDiagnosticReport(
      id: 'rep-1',
      patientId: 'patient-1',
      title: 'Metabolic Panel',
      effectiveDateTime: DateTime.utc(2026, 11, 2, 8, 30),
      observationIds: const ['obs-1', 'obs-2'],
      attachmentSha256: 'abc123def456',
      provenance: labProvenance,
    );

    final docRef = FhirDocumentReference(
      id: 'doc-1',
      patientId: 'patient-1',
      title: 'Metabolic Panel PDF',
      contentType: 'application/pdf',
      sha256: 'abc123def456',
      sizeBytes: 42100,
      date: DateTime.utc(2026, 11, 2, 9, 0),
      provenance: labProvenance,
    );

    final bundle = FhirBundle(
      id: 'bundle-1',
      timestamp: DateTime.utc(2026, 11, 4, 10, 0),
      entries: [patient, report, numericObs, qualitativeObs, stepObs, docRef],
    );

    final encodedJson =
        jsonDecode(jsonEncode(bundle.toJson())) as Map<String, Object?>;
    final parsed = FhirBundle.fromJson(encodedJson);

    expect(parsed, isA<Success<FhirBundle>>());
    expect((parsed as Success<FhirBundle>).value, equals(bundle));
  });

  test('FhirBundle.fromJson rejects unsupported resource types and malformed payloads', () {
    final invalidType = FhirBundle.fromJson({
      'resourceType': 'Patient',
      'id': 'p1',
    });
    expect(invalidType, isA<Failure<FhirBundle>>());
    expect(
      (invalidType as Failure<FhirBundle>).error,
      isA<ValidationFailure>(),
    );

    final unknownEntry = FhirBundle.fromJson({
      'resourceType': 'Bundle',
      'id': 'b1',
      'timestamp': '2026-11-04T10:00:00Z',
      'entry': [
        {
          'resource': {'resourceType': 'MedicationRequest', 'id': 'm1'},
        },
      ],
    });
    expect(unknownEntry, isA<Failure<FhirBundle>>());
    expect(
      (unknownEntry as Failure<FhirBundle>).error,
      isA<ValidationFailure>(),
    );

    final missingProvenance = FhirBundle.fromJson({
      'resourceType': 'Bundle',
      'id': 'b1',
      'timestamp': '2026-11-04T10:00:00Z',
      'entry': [
        {
          'resource': {
            'resourceType': 'Patient',
            'id': 'p1',
            'name': [
              {'text': 'No Provenance'},
            ],
          },
        },
      ],
    });
    expect(missingProvenance, isA<Failure<FhirBundle>>());
    expect(
      (missingProvenance as Failure<FhirBundle>).error,
      isA<ValidationFailure>(),
    );
  });
}
