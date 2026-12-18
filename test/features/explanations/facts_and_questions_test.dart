import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/features/explanations/domain/question_templates.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  test('visit facts never include notes', () async {
    await fx.labResult('Hemoglobin', DateTime(2026, 6, 14), 12.4, 'g/dL');
    await fx.labResult('Hemoglobin', DateTime(2026, 11, 12), 11.2, 'g/dL');

    final facts = await fx.visit(DateTime(2026, 6, 1), DateTime(2026, 11, 20));

    expect(
      facts.toJson().keys,
      everyElement(
        isIn([
          'period',
          'changes',
          'qualitativeChanges',
          'unretested',
          'homeMetricChanges',
          'hba1c',
          'betweenVisits',
          'notRecordedRecently',
        ]),
      ),
    );
  });

  test(
    'the cycle day shows next to a ferritin report and not a lipid report',
    () async {
      await fx.home('menstrual_period', DateTime(2026, 11, 3, 7), 1);
      await fx.report(
        'iron',
        DateTime(2026, 11, 12),
        (id) => [
          fx
              .labObservation(
                'Ferritin',
                DateTime(2026, 11, 12),
                8,
                'ng/mL',
                low: 15,
                high: 150,
                reportId: id,
              )
              .copyWith(
                code: const FhirCodeableConcept(
                  coding: [
                    FhirCoding(system: 'http://loinc.org', code: '2276-4'),
                  ],
                  text: 'Ferritin',
                ),
              ),
        ],
      );
      await fx.report(
        'lipids',
        DateTime(2026, 11, 12),
        (id) => [
          fx.labObservation(
            'LDL Cholesterol',
            DateTime(2026, 11, 12),
            118,
            'mg/dL',
            low: 0,
            high: 130,
            reportId: id,
          ),
        ],
      );

      final iron = await fx.reportFacts('iron');
      final lipids = await fx.reportFacts('lipids');

      expect(iron.around.map((l) => l.label), contains('Cycle day'));
      expect(lipids.around.map((l) => l.label), isNot(contains('Cycle day')));
    },
  );

  test(
    'a test with numeric and text results yields one question with its own id',
    () async {
      await fx.labResult(
        'Hemoglobin',
        DateTime(2026, 6, 14),
        12.4,
        'g/dL',
        low: 12,
        high: 16,
      );
      await fx.labResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 8),
        11.2,
        'g/dL',
        low: 12,
        high: 16,
      );
      await fx.qualitativeResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 9),
        'Borderline',
        interpretation: ObservationInterpretation.abnormal,
      );
      await fx.qualitativeResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 10),
        'Reduced',
        interpretation: ObservationInterpretation.abnormal,
      );

      final facts = await fx.visit(
        DateTime(2026, 6, 1),
        DateTime(2026, 11, 20),
      );
      final ids = [
        for (final q in buildVisitQuestions(
          facts,
          today: DateTime(2026, 11, 20),
        ))
          q.id,
      ];

      expect(ids, isNotEmpty);
      expect(ids.toSet(), hasLength(ids.length));
    },
  );
}
