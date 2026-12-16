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
      [for (final c in (ambiguous as SuggestedOutcome).candidates) c.code],
      ['2885-2', '2884-5'],
    );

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
      customMetrics: const [
        MatchCandidate(
          code: 'custom:urine:protein',
          name: 'Protein',
          tier: MatchTier.fuzzy,
        ),
      ],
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

  test('never suggests the trend a name already belongs to', () {
    final resolver = MetricResolver(
      normalizer: MetricNormalizer(),
      customMetrics: const [
        MatchCandidate(
          code: 'custom:hemoglobin_total',
          name: 'Hemoglobin Total',
          tier: MatchTier.fuzzy,
        ),
        MatchCandidate(
          code: 'custom:urine:protein',
          name: 'Protein',
          tier: MatchTier.fuzzy,
        ),
      ],
    );
    final hemoglobin = resolver.resolve(
      label: 'Hemoglobin Total',
      unit: 'g/dL',
    );
    expect(
      [for (final c in (hemoglobin as SuggestedOutcome).candidates) c.code],
      ['718-7'],
    );
    expect(
      resolver.resolve(
        label: 'Protein',
        specimen: Specimen.urine,
        isStatus: true,
      ),
      isA<NoMatchOutcome>(),
    );
  });
}
