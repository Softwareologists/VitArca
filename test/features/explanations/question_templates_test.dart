import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/features/explanations/domain/question_templates.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  Future<List<String>> questions(
    DateTime start,
    DateTime end,
    DateTime today,
  ) async {
    final facts = await fx.visit(start, end);
    return [for (final q in buildVisitQuestions(facts, today: today)) q.text];
  }

  test('question templates match the spec word for word', () async {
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
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    expect(
      await questions(
        DateTime(2026, 6, 1),
        DateTime(2026, 11, 20),
        DateTime(2026, 11, 20),
      ),
      [
        'My hemoglobin went from 12.4 g/dL on 14 Jun 2026 to 11.2 g/dL on '
            '12 Nov 2026. Is this drop of any concern?',
      ],
    );
  });

  test('not-retested waits 90 days', () async {
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 1, 1),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    final start = DateTime(2025, 12, 1);
    final end = DateTime(2026, 6, 1);

    expect(await questions(start, end, DateTime(2026, 1, 1 + 89)), isEmpty);
    expect(await questions(start, end, DateTime(2026, 1, 1 + 91)), [
      'My hemoglobin was flagged low on 1 Jan 2026 and hasn\'t been retested '
          'since. Is it time to recheck it?',
    ]);
  });

  test('a home metric average that moved 10% asks the spec question', () async {
    for (var day = 1; day <= 7; day++) {
      await fx.home('heart_rate', DateTime(2026, 11, day, 8), 60);
      await fx.home('heart_rate', DateTime(2026, 11, day + 7, 8), 70);
    }

    expect(
      await questions(
        DateTime(2026, 11, 8),
        DateTime(2026, 11, 14),
        DateTime(2026, 11, 14),
      ),
      [
        'My average heart rate was 60 bpm from 1 Nov 2026 to 7 Nov 2026 and '
            '70 bpm from 8 Nov 2026 to 14 Nov 2026. Is this change of any '
            'concern?',
      ],
    );
  });

  test('an HbA1c coded 17856-6 shows one decimal in its question', () async {
    final base = fx.labObservation(
      'Glycated Hb by HPLC',
      DateTime(2026, 11, 10),
      7.0,
      '%',
    );
    await fx.repo.saveStandaloneObservation(
      base.copyWith(
        code: const FhirCodeableConcept(
          text: 'Glycated Hb by HPLC',
          coding: [
            FhirCoding(
              system: 'http://loinc.org',
              code: '17856-6',
              display: 'Hemoglobin A1c/Hemoglobin.total in Blood by HPLC',
            ),
          ],
        ),
      ),
    );
    for (var day = 1; day <= 20; day++) {
      await fx.home('blood_glucose', DateTime(2026, 11, 10 - day, 8), 110);
    }

    final asked = await questions(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 20),
      DateTime(2026, 11, 20),
    );
    expect(asked.single, startsWith('My HbA1c of 7.0% on 10 Nov 2026'));
  });

  test('an HbA1c far from home glucose asks the spec question', () async {
    await fx.labResult('Hemoglobin A1c', DateTime(2026, 11, 10), 7.0, '%');
    for (var day = 1; day <= 20; day++) {
      await fx.home('blood_glucose', DateTime(2026, 11, 10 - day, 8), 110);
    }

    expect(
      await questions(
        DateTime(2026, 10, 1),
        DateTime(2026, 11, 20),
        DateTime(2026, 11, 20),
      ),
      [
        'My HbA1c of 7.0% on 10 Nov 2026 corresponds to an estimated average '
            'glucose of 154 mg/dL, while my home readings in the 90 days '
            'before averaged 110 mg/dL. Is this difference of any concern?',
      ],
    );
  });

  test(
    'a text result that turned positive asks with "change" and no unit',
    () async {
      await fx.qualitativeResult(
        'Urine Protein',
        DateTime(2026, 6, 14),
        'Negative',
        interpretation: ObservationInterpretation.normal,
      );
      await fx.qualitativeResult(
        'Urine Protein',
        DateTime(2026, 11, 12),
        'Positive',
        interpretation: ObservationInterpretation.abnormal,
      );

      expect(
        await questions(
          DateTime(2026, 6, 1),
          DateTime(2026, 11, 20),
          DateTime(2026, 11, 20),
        ),
        [
          'My urine protein went from Negative on 14 Jun 2026 to Positive on '
              '12 Nov 2026. Is this change of any concern?',
        ],
      );
    },
  );

  test('results with no direction or no movement get no question', () async {
    await fx.qualitativeResult(
      'Urine Protein',
      DateTime(2026, 1, 1),
      'Positive',
      interpretation: ObservationInterpretation.abnormal,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 6, 14),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 7, 14),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    expect(
      await questions(
        DateTime(2026, 5, 1),
        DateTime(2026, 7, 20),
        DateTime(2026, 7, 20),
      ),
      isEmpty,
    );
  });

  test('a profile that prefers pounds sees lb, never kg', () async {
    for (var day = 1; day <= 7; day++) {
      await fx.home('body_weight', DateTime(2026, 11, day, 8), 60);
      await fx.home('body_weight', DateTime(2026, 11, day + 7, 8), 70);
    }
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 11, 2),
      13,
      'g/dL',
      low: 12,
      high: 16,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 12, 1),
      9,
      'g/dL',
      low: 12,
      high: 16,
    );

    final facts = await fx.visit(DateTime(2026, 11, 8), DateTime(2026, 11, 14));
    final text =
        jsonEncode(facts.toJson()) +
        buildVisitQuestions(
          facts,
          today: DateTime(2026, 11, 14),
        ).map((q) => q.text).join();

    expect(
      text,
      contains('from 13.0 g/dL on 2 Nov 2026 to 11.2 g/dL on 12 Nov 2026'),
    );
    expect(text, contains('Weight near 2 Nov 2026'));
    expect(text, contains(' lb'));
    expect(text, isNot(contains('kg')));
  });
}
