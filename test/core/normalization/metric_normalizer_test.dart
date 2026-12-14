import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';

void main() {
  late MetricNormalizer normalizer;

  const provenance = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Test Lab',
  );

  setUp(() {
    normalizer = MetricNormalizer();
  });

  test('normalizes multi-lab glucose aliases and units to canonical LOINC 2345-7 in mg/dL', () {
    final labA = FhirObservation(
      id: 'o1',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'FBS'),
      effectiveDateTime: DateTime.utc(2026, 1, 10),
      valueQuantity: const FhirQuantity(value: 108, unit: 'mg/dl'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 70, unit: 'mg/dL'),
          high: FhirQuantity(value: 99, unit: 'mg/dL'),
        ),
      ],
      provenance: provenance,
    );

    final labB = FhirObservation(
      id: 'o2',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Fasting Blood Sugar'),
      effectiveDateTime: DateTime.utc(2026, 2, 10),
      valueQuantity: const FhirQuantity(value: 5.2, unit: 'mmol/l'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
          high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
        ),
      ],
      provenance: provenance,
    );

    final normA = normalizer.normalizeObservation(labA);
    final normB = normalizer.normalizeObservation(labB);

    expect(normA.canonicalCode, equals('2345-7'));
    expect(normB.canonicalCode, equals('2345-7'));
    expect(normA.normalizedUnit, equals('mg/dL'));
    expect(normB.normalizedUnit, equals('mg/dL'));
    expect(normA.normalizedValue, closeTo(108.0, 0.01));
    expect(normB.normalizedValue, closeTo(93.69, 0.05));
    expect(normB.normalizedRefLow, closeTo(70.27, 0.1));
    expect(normB.normalizedRefHigh, closeTo(99.10, 0.1));
    expect(normA.interpretation, equals(ObservationInterpretation.high));
    expect(normB.interpretation, equals(ObservationInterpretation.normal));
    expect(
      normA.observation.code.coding.any((c) => c.code == '2345-7'),
      isTrue,
    );
  });

  test('accurately converts units across HbA1c, lipids, hemoglobin, creatinine, and weight', () {
    final hba1c = normalizer.convertValue(
      loincCode: '4548-4',
      value: 48,
      fromUnit: 'mmol/mol',
      toUnit: '%',
    );
    expect((hba1c as Success<double>).value, closeTo(6.54, 0.02));

    final ldl = normalizer.convertValue(
      loincCode: '13457-7',
      value: 2.6,
      fromUnit: 'mmol/L',
      toUnit: 'mg/dL',
    );
    expect((ldl as Success<double>).value, closeTo(100.54, 0.1));

    final hb = normalizer.convertValue(
      loincCode: '718-7',
      value: 142,
      fromUnit: 'g/L',
      toUnit: 'g/dL',
    );
    expect((hb as Success<double>).value, closeTo(14.2, 0.01));

    final creatinine = normalizer.convertValue(
      loincCode: '2160-0',
      value: 88.4,
      fromUnit: 'µmol/L',
      toUnit: 'mg/dL',
    );
    expect((creatinine as Success<double>).value, closeTo(1.0, 0.01));

    final weight = normalizer.convertValue(
      loincCode: '29463-7',
      value: 154.324,
      fromUnit: 'lbs',
      toUnit: 'kg',
    );
    expect((weight as Success<double>).value, closeTo(70.0, 0.05));
  });

  test('rejects unsupported unit conversions with ValidationFailure', () {
    final invalid = normalizer.convertValue(
      loincCode: '718-7',
      value: 14.0,
      fromUnit: 'kg',
      toUnit: 'g/dL',
    );
    expect(invalid, isA<Failure<double>>());
    expect((invalid as Failure<double>).error, isA<ValidationFailure>());
  });

  test('assigns deterministic custom code and evaluates reference ranges for unknown tests', () {
    final customObs = FhirObservation(
      id: 'o-custom',
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Vitamin D (25-OH)'),
      effectiveDateTime: DateTime.utc(2026, 3, 1),
      valueQuantity: const FhirQuantity(value: 18.0, unit: 'ng/mL'),
      referenceRange: const [
        FhirReferenceRange(
          low: FhirQuantity(value: 30.0, unit: 'ng/mL'),
          high: FhirQuantity(value: 100.0, unit: 'ng/mL'),
        ),
      ],
      provenance: provenance,
    );

    final normalized = normalizer.normalizeObservation(customObs);
    expect(normalized.canonicalCode, equals('custom:vitamin_d_25_oh'));
    expect(normalized.normalizedValue, equals(18.0));
    expect(normalized.interpretation, equals(ObservationInterpretation.low));
  });
}
