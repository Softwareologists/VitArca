import 'dart:math';

import 'package:vitarca/core/normalization/match_rule_repository.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/utils/result.dart';

typedef LabelReindexer = Future<Result<int>> Function({
  String? normalizedLabel,
});

/// Records the user's test name decisions and regroups the readings they
/// touch: past readings with the same printed name move with the rule, and
/// move back when the rule is removed.
class MatchRuleService {
  MatchRuleService({
    required this.repository,
    required this.normalizer,
    required this.reindex,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final MatchRuleRepository repository;
  final MetricNormalizer normalizer;
  final LabelReindexer reindex;
  final DateTime Function() _now;

  Future<Result<List<MatchRule>>> listRules() => repository.listRules();

  Future<Result<MatchRule>> acceptMatch({
    required String label,
    required Specimen specimen,
    required MatchCandidate candidate,
  }) => _save(
    label: label,
    specimen: specimen,
    decision: MatchDecision.accept,
    source: candidate.ruleSource,
    targetCode: candidate.code,
    targetName: candidate.name,
  );

  Future<Result<MatchRule>> keepSeparate({
    required String label,
    required Specimen specimen,
    required MatchSource source,
  }) => _save(
    label: label,
    specimen: specimen,
    decision: MatchDecision.separate,
    source: source,
  );

  Future<Result<void>> removeRule(String id) async {
    final deleted = await repository.deleteRule(id);
    if (deleted is Failure<MatchRule?>) return Failure(deleted.error);
    final rule = (deleted as Success<MatchRule?>).value;
    normalizer.matchRules.remove(id);
    if (rule == null) return const Success(null);
    final reindexed = await reindex(normalizedLabel: rule.normalizedLabel);
    if (reindexed is Failure<int>) return Failure(reindexed.error);
    return const Success(null);
  }

  /// Adds rules from a backup. A rule the device already has for the same
  /// label and specimen wins. Returns how many rules were added.
  Future<Result<int>> mergeRules(List<MatchRule> incoming) async {
    final existing = await repository.listRules();
    if (existing is Failure<List<MatchRule>>) return Failure(existing.error);
    final keys = {
      for (final rule in (existing as Success<List<MatchRule>>).value) rule.key,
    };
    var added = 0;
    for (final rule in incoming) {
      if (!keys.add(rule.key)) continue;
      final saved = await repository.saveRule(rule);
      if (saved is Failure<void>) return Failure(saved.error);
      normalizer.matchRules.put(rule);
      final reindexed = await reindex(normalizedLabel: rule.normalizedLabel);
      if (reindexed is Failure<int>) return Failure(reindexed.error);
      added += 1;
    }
    return Success(added);
  }

  /// Drops from the in-memory rule book the given rules that the database does
  /// not hold, such as rules added by a restore that was rolled back.
  Future<void> discardUnsaved(List<MatchRule> rules) async {
    final stored = await repository.listRules();
    if (stored is! Success<List<MatchRule>>) return;
    final storedIds = {for (final rule in stored.value) rule.id};
    for (final rule in rules) {
      if (!storedIds.contains(rule.id)) normalizer.matchRules.remove(rule.id);
    }
  }

  Future<Result<MatchRule>> _save({
    required String label,
    required Specimen specimen,
    required MatchDecision decision,
    required MatchSource source,
    String? targetCode,
    String? targetName,
  }) async {
    final normalizedLabel = normalizeMetricLabel(label);
    final rule = MatchRule(
      id: _newId(),
      normalizedLabel: normalizedLabel,
      printedLabel: label.trim(),
      specimen: MatchRule.ruleSpecimen(specimen),
      decision: decision,
      source: source,
      createdAt: _now().toUtc(),
      targetCode: targetCode,
      targetName: targetName,
    );
    final saved = await repository.saveRule(rule);
    if (saved is Failure<void>) return Failure(saved.error);
    normalizer.matchRules.put(rule);
    final reindexed = await reindex(normalizedLabel: normalizedLabel);
    if (reindexed is Failure<int>) return Failure(reindexed.error);
    return Success(rule);
  }

  String _newId() {
    final micros = _now().toUtc().microsecondsSinceEpoch;
    final suffix = Random.secure()
        .nextInt(0x10000)
        .toRadixString(16)
        .padLeft(4, '0');
    return 'rule-$micros-$suffix';
  }
}
