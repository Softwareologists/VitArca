import 'package:equatable/equatable.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/specimen.dart';

/// Whether the user joined a printed test name to a metric or kept it apart.
enum MatchDecision {
  accept('accept'),
  separate('separate');

  const MatchDecision(this.wireValue);

  final String wireValue;

  static MatchDecision fromWire(String raw) =>
      raw == separate.wireValue ? separate : accept;
}

/// Which matching tier proposed the rule the user decided on.
enum MatchSource {
  fuzzy('fuzzy'),
  ai('ai'),
  loinc('loinc'),
  manual('manual');

  const MatchSource(this.wireValue);

  final String wireValue;

  static MatchSource fromWire(String raw) => MatchSource.values.firstWhere(
    (s) => s.wireValue == raw,
    orElse: () => MatchSource.manual,
  );
}

/// A user decision about one printed test name in one specimen.
class MatchRule extends Equatable {
  const MatchRule({
    required this.id,
    required this.normalizedLabel,
    required this.specimen,
    required this.decision,
    required this.source,
    required this.createdAt,
    this.targetCode,
    this.targetName,
    this.printedLabel,
  });

  final String id;
  final String normalizedLabel;

  /// The test name as the report printed it when the user decided; null for
  /// rules saved before it was kept.
  final String? printedLabel;

  /// Never [Specimen.unknown]: a rule for blood also covers unknown rows.
  final Specimen specimen;
  final MatchDecision decision;
  final MatchSource source;
  final DateTime createdAt;
  final String? targetCode;
  final String? targetName;

  static Specimen ruleSpecimen(Specimen specimen) =>
      specimen == Specimen.unknown ? Specimen.blood : specimen;

  String get key => '$normalizedLabel|${specimen.wireValue}';

  @override
  List<Object?> get props => [
    id,
    normalizedLabel,
    specimen,
    decision,
    source,
    createdAt,
    targetCode,
    targetName,
    printedLabel,
  ];
}

/// The rules in force, held in memory for fast lookup during normalization.
class MatchRuleBook {
  MatchRuleBook([Iterable<MatchRule> rules = const []]) {
    replaceAll(rules);
  }

  final Map<String, MatchRule> _byKey = {};

  List<MatchRule> get rules => List.unmodifiable(_byKey.values);

  void replaceAll(Iterable<MatchRule> rules) {
    _byKey
      ..clear()
      ..addEntries(rules.map((r) => MapEntry(r.key, r)));
  }

  void put(MatchRule rule) => _byKey[rule.key] = rule;

  void remove(String id) => _byKey.removeWhere((_, r) => r.id == id);

  MatchRule? lookup(String label, Specimen specimen) {
    final normalized = normalizeMetricLabel(label);
    if (normalized.isEmpty) return null;
    return _byKey['$normalized|${MatchRule.ruleSpecimen(specimen).wireValue}'];
  }
}

const String _conceptMapUrl = 'urn:vitarca:test-name-matches';
const String _separateCode = 'not-related-to';

/// Writes the rules as one FHIR ConceptMap, one element per rule.
Map<String, Object?> matchRulesToConceptMap(List<MatchRule> rules) => {
  'resourceType': 'ConceptMap',
  'url': _conceptMapUrl,
  'status': 'active',
  'group': [
    {
      'element': [
        for (final rule in rules)
          {
            'code': rule.normalizedLabel,
            if (rule.printedLabel != null) 'display': rule.printedLabel,
            'extension': [
              {'url': 'urn:vitarca:rule-id', 'valueString': rule.id},
              {
                'url': 'urn:vitarca:specimen',
                'valueString': rule.specimen.wireValue,
              },
              {
                'url': 'urn:vitarca:rule-source',
                'valueString': rule.source.wireValue,
              },
              {
                'url': 'urn:vitarca:created-at',
                'valueDateTime': rule.createdAt.toUtc().toIso8601String(),
              },
            ],
            'target': [
              {
                if (rule.targetCode != null) 'code': rule.targetCode,
                if (rule.targetName != null) 'display': rule.targetName,
                'equivalence': rule.decision == MatchDecision.accept
                    ? 'equivalent'
                    : _separateCode,
              },
            ],
          },
      ],
    },
  ],
};

/// Reads rules written by [matchRulesToConceptMap]; skips malformed elements.
List<MatchRule> matchRulesFromConceptMap(Object? json) {
  if (json is! Map<String, Object?> || json['url'] != _conceptMapUrl) {
    return const [];
  }
  final rules = <MatchRule>[];
  final groups = json['group'];
  if (groups is! List) return const [];
  for (final group in groups.whereType<Map<String, Object?>>()) {
    final elements = group['element'];
    if (elements is! List) continue;
    for (final element in elements.whereType<Map<String, Object?>>()) {
      final label = element['code'];
      final targets = element['target'];
      if (label is! String ||
          targets is! List ||
          targets.isEmpty ||
          targets.first is! Map<String, Object?>) {
        continue;
      }
      final target = targets.first as Map<String, Object?>;
      final ext = <String, String>{};
      final extensions = element['extension'];
      if (extensions is List) {
        for (final e in extensions.whereType<Map<String, Object?>>()) {
          final value = e['valueString'] ?? e['valueDateTime'];
          if (e['url'] is String && value is String) {
            ext[e['url'] as String] = value;
          }
        }
      }
      final id = ext['urn:vitarca:rule-id'];
      if (id == null) continue;
      rules.add(
        MatchRule(
          id: id,
          normalizedLabel: label,
          printedLabel: element['display'] is String
              ? element['display'] as String
              : null,
          specimen: MatchRule.ruleSpecimen(
            Specimen.fromWire(ext['urn:vitarca:specimen']),
          ),
          decision: target['equivalence'] == _separateCode
              ? MatchDecision.separate
              : MatchDecision.accept,
          source: MatchSource.fromWire(ext['urn:vitarca:rule-source'] ?? ''),
          createdAt:
              DateTime.tryParse(ext['urn:vitarca:created-at'] ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          targetCode: target['code'] is String
              ? target['code'] as String
              : null,
          targetName: target['display'] is String
              ? target['display'] as String
              : null,
        ),
      );
    }
  }
  return rules;
}
