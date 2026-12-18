import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/core/normalization/specimen.dart';

const _header =
    'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
    'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK';

const _rows = [
  '2132-9\tCobalamin\tSer/Plas\tQn\tCHEM\tVit B12 SerPl-mCnc\t'
      'Cobalamin [Mass/volume] in Serum or Plasma\tB12;Cyanocobalamin\tpg/mL\t50',
  '2885-2\tProtein\tSer/Plas\tQn\tCHEM\tProt SerPl-mCnc\t'
      'Protein [Mass/volume] in Serum or Plasma\tTotal protein\tg/dL\t30',
  '2884-5\tProtein\tSer/Plas\tQn\tCHEM\tProt Fr SerPl\t'
      'Protein fractions in Serum or Plasma\t\tg/dL\t900',
  '2888-6\tProtein\tUrine\tQn\tUA\tProt Ur-mCnc\t'
      'Protein [Mass/volume] in Urine\t\tmg/dL\t60',
];

MatchRule _rule(String label, MatchDecision decision, {String? code}) =>
    MatchRule(
      id: 'rule-$label',
      normalizedLabel: label,
      specimen: Specimen.blood,
      decision: decision,
      source: MatchSource.manual,
      createdAt: DateTime.utc(2026, 12, 1),
      targetCode: code,
      targetName: code == null ? null : 'My creatinine',
    );

void main() {
  test('resolves lab names through each matching tier', () {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.80\n$_header\n${_rows.join('\n')}\n',
    );
    final normalizer = MetricNormalizer();
    final resolver = MetricResolver(normalizer: normalizer, knowledgeBase: kb);

    final overlay = resolver.resolve(label: 'S. Creatinine', unit: 'mg/dL');
    expect((overlay as MatchedOutcome).candidate.code, '2160-0');
    expect(overlay.candidate.tier, MatchTier.overlay);

    final loinc = resolver.resolve(label: 'Cobalamin', unit: 'pg/mL');
    expect((loinc as MatchedOutcome).candidate.code, '2132-9');

    final ambiguous = resolver.resolve(label: 'Protein', unit: 'g/dL');
    expect(
      [for (final c in (ambiguous as AutoMatchedOutcome).candidates) c.code],
      ['2885-2', '2884-5'],
    );

    final urine = resolver.resolve(
      label: 'Protein',
      specimen: Specimen.urine,
      unit: 'mg/dL',
    );
    expect((urine as MatchedOutcome).candidate.code, '2888-6');

    final fuzzy = resolver.resolve(label: 'Vit B12 level', unit: 'pg/mL');
    final suggested = (fuzzy as SuggestedOutcome).candidates.first;
    expect(suggested.code, '2132-9');
    expect(suggested.tier, MatchTier.fuzzy);

    normalizer.matchRules.replaceAll([
      _rule('creatinine', MatchDecision.accept, code: 'custom:my_creat'),
      _rule('vit b12 level', MatchDecision.separate),
    ]);
    final ruled = resolver.resolve(label: 'Creatinine', unit: 'mg/dL');
    expect((ruled as MatchedOutcome).candidate.code, 'custom:my_creat');
    expect(ruled.candidate.tier, MatchTier.rule);

    final separate = resolver.resolve(label: 'Vit B12 level', unit: 'pg/mL');
    expect((separate as NoMatchOutcome).keptSeparate, isTrue);
  });

  test('a tier with many names keeps the first 3 as chips and up to 15 for the AI', () {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.80\n$_header\n'
      '${[for (var i = 1; i <= 20; i++) '9$i-0\tQuorbium\tSer/Plas\tQn\tCHEM\tQb$i SerPl\tQuorbium $i in Serum\t\tug/dL\t0'].join('\n')}\n',
    );
    final resolver = MetricResolver(
      normalizer: MetricNormalizer(),
      knowledgeBase: kb,
    );

    for (final label in ['Quorbium', 'Quorbium total']) {
      final outcome =
          resolver.resolve(label: label, unit: 'ug/dL') as SuggestedOutcome;
      expect(outcome.pool, hasLength(MetricResolver.maxRanked));
      expect(
        outcome.candidates,
        outcome.pool.take(MetricResolver.maxSuggestions).toList(),
      );
    }
  });

  test('ranks a term first when one of its LOINC synonyms names the test', () {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.83\n$_header\n'
      '1521-4\tGlucose^2H post meal\tSer/Plas\tQn\tCHAL.ROUTINE\t'
      'Glucose 2h p meal SerPl-mCnc\t'
      'Glucose [Mass/volume] in Serum or Plasma --2 hours post meal\t'
      '2h p meal; Glucose tolerance; Level; Post Pran; Post prandial; PP\t'
      'mg/dL\t3716\n'
      '1558-6\tGlucose^post CFst\tSer/Plas\tQn\tCHAL.ROUTINE\t'
      'Glucose p fast SerPl-mCnc\t'
      'Fasting glucose [Mass/volume] in Serum or Plasma\t'
      'Calorie Fast; Fasting; Glucose tolerance; Level; p fast\tmg/dL\t410\n',
    );
    final resolver = MetricResolver(
      normalizer: MetricNormalizer(),
      knowledgeBase: kb,
    );

    final outcome = resolver.resolve(
      label: 'Glucose Post Prandial',
      unit: 'mg/dL',
    );

    expect((outcome as SuggestedOutcome).candidates.first.code, '1521-4');
  });

  test('suggests only metrics of the same specimen and value kind', () {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.80\n$_header\n'
      '2823-3\tPotassium\tSer/Plas\tQn\tCHEM\tPotassium SerPl-sCnc\t'
      'Potassium [Moles/volume] in Serum or Plasma\tRandom;K\tmmol/L\t5\n',
    );
    final resolver = MetricResolver(
      normalizer: MetricNormalizer(),
      knowledgeBase: kb,
    );
    List<String> suggested(MatchOutcome outcome) => switch (outcome) {
      SuggestedOutcome(:final candidates) => [
        for (final c in candidates) c.code,
      ],
      _ => const [],
    };

    expect(suggested(resolver.resolve(label: 'Urine Glucose')), isEmpty);
    expect(
      suggested(
        resolver.resolve(
          label: 'Glucose Strip',
          specimen: Specimen.blood,
          isStatus: true,
        ),
      ),
      isEmpty,
    );
    expect(
      suggested(
        resolver.resolve(label: 'Total Protein', specimen: Specimen.blood),
      ),
      isEmpty,
    );
    expect(suggested(resolver.resolve(label: 'Random Cortisol')), isEmpty);
  });

  group('automatic matches', () {
    const ferritinRows = [
      '20567-4\tFerritin\tSer/Plas\tQn\tCHEM\tFerritin SerPl IA-mCnc\t'
          'Ferritin [Mass/volume] in Serum or Plasma by Immunoassay\t'
          'Ferr; Serum or plasma\tng/mL\t772',
      '2276-4\tFerritin\tSer/Plas\tQn\tCHEM\tFerritin SerPl-mCnc\t'
          'Ferritin [Mass/volume] in Serum or Plasma\t'
          'Ferr; Serum or plasma\tng/mL\t151',
    ];

    test('Ferritin applies the better ranked term and keeps the other', () {
      final kb = LoincKnowledgeBase.parseTsv(
        '#LOINC\t2.83\n$_header\n${ferritinRows.join('\n')}\n',
      );
      final resolver = MetricResolver(
        normalizer: MetricNormalizer(),
        knowledgeBase: kb,
      );

      final outcome = resolver.resolve(label: 'Ferritin', unit: 'ng/mL');

      expect(
        [for (final c in (outcome as AutoMatchedOutcome).candidates) c.code],
        ['2276-4', '20567-4'],
      );
    });

    const ten = [
      'alpha',
      'bravo',
      'charlie',
      'delta',
      'echo',
      'foxtrot',
      'golf',
      'hotel',
      'india',
      'juliet',
    ];

    String term(String code, List<String> words) =>
        '$code\t${words.join(' ')}\tSer/Plas\tQn\tCHEM\t${words.join(' ')}\t'
        '${words.join(' ')}\t\tmg/dL\t';

    MatchOutcome resolveAgainst(List<String> label, List<List<String>> terms) {
      final kb = LoincKnowledgeBase.parseTsv(
        '#LOINC\t2.83\n$_header\n'
        '${[for (var i = 0; i < terms.length; i++) term('9${i}00-0', terms[i])].join('\n')}\n',
      );
      return MetricResolver(
        normalizer: MetricNormalizer(),
        knowledgeBase: kb,
      ).resolve(label: label.join(' '));
    }

    test('a top score of 1.0 far ahead of the second is automatic', () {
      final outcome = resolveAgainst(ten, [
        [...ten, 'kilo'],
        ten.take(7).toList(),
      ]);

      expect(outcome, isA<AutoMatchedOutcome>());
    });

    test('a margin under 0.1 over the second stays a suggestion', () {
      final outcome = resolveAgainst(ten, [
        [...ten, 'kilo'],
        [...ten, 'lima'],
      ]);

      expect(outcome, isA<SuggestedOutcome>());
    });

    test('a top score of exactly 0.9 is automatic', () {
      final nine = ten.take(9).toList();

      expect(resolveAgainst(nine, [ten]), isA<AutoMatchedOutcome>());
    });

    test('a lead of exactly 0.1 is automatic', () {
      final nine = ten.take(9).toList();
      final outcome = resolveAgainst(nine, [
        ten,
        [...ten.take(8), 'kilo', 'lima'],
      ]);

      expect(outcome, isA<AutoMatchedOutcome>());
    });

    test('exact terms with no common-test rank stay a suggestion', () {
      final kb = LoincKnowledgeBase.parseTsv(
        '#LOINC\t2.83\n$_header\n'
        '1111-1\tZinc\tSer/Plas\tQn\tCHEM\tZn A\tZinc A\t\tug/dL\t\n'
        '2222-2\tZinc\tSer/Plas\tQn\tCHEM\tZn B\tZinc B\t\tug/dL\t\n',
      );
      final outcome = MetricResolver(
        normalizer: MetricNormalizer(),
        knowledgeBase: kb,
      ).resolve(label: 'Zinc', unit: 'ug/dL');

      expect(outcome, isA<SuggestedOutcome>());
    });

    test('a top score of 0.857 stays a suggestion', () {
      final six = ten.take(6).toList();

      expect(
        resolveAgainst(six, [
          [...six, 'kilo'],
        ]),
        isA<SuggestedOutcome>(),
      );
    });
  });
}
