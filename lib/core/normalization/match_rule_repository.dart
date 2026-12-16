import 'package:drift/drift.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';

/// Stores the user's test name match rules. One rule exists per printed
/// label and specimen; saving another replaces it.
class MatchRuleRepository {
  const MatchRuleRepository(this._db);

  final AppDatabase _db;

  Future<Result<List<MatchRule>>> listRules() async {
    try {
      final rows = await (_db.select(
        _db.metricMatchRules,
      )..orderBy([(r) => OrderingTerm.desc(r.createdAt)])).get();
      return Success([for (final row in rows) _toRule(row)]);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to load test name matches: $error',
          cause: error,
        ),
      );
    }
  }

  Future<Result<void>> saveRule(MatchRule rule) async {
    try {
      await _db.transaction(() async {
        await (_db.delete(_db.metricMatchRules)..where(
              (r) =>
                  r.normalizedLabel.equals(rule.normalizedLabel) &
                  r.specimen.equals(rule.specimen.wireValue),
            ))
            .go();
        await _db
            .into(_db.metricMatchRules)
            .insert(
              MetricMatchRulesCompanion.insert(
                id: rule.id,
                normalizedLabel: rule.normalizedLabel,
                printedLabel: Value(rule.printedLabel),
                specimen: rule.specimen.wireValue,
                targetCode: Value(rule.targetCode),
                targetName: Value(rule.targetName),
                decision: rule.decision.wireValue,
                source: rule.source.wireValue,
                createdAt: rule.createdAt.millisecondsSinceEpoch,
              ),
            );
      });
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save test name match: $error', cause: error),
      );
    }
  }

  Future<Result<MatchRule?>> deleteRule(String id) async {
    try {
      final row = await (_db.select(
        _db.metricMatchRules,
      )..where((r) => r.id.equals(id))).getSingleOrNull();
      if (row == null) return const Success(null);
      await (_db.delete(
        _db.metricMatchRules,
      )..where((r) => r.id.equals(id))).go();
      return Success(_toRule(row));
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to remove test name match: $error',
          cause: error,
        ),
      );
    }
  }

  static MatchRule _toRule(MetricMatchRule row) => MatchRule(
    id: row.id,
    normalizedLabel: row.normalizedLabel,
    printedLabel: row.printedLabel,
    specimen: MatchRule.ruleSpecimen(Specimen.fromWire(row.specimen)),
    decision: MatchDecision.fromWire(row.decision),
    source: MatchSource.fromWire(row.source),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt, isUtc: true),
    targetCode: row.targetCode,
    targetName: row.targetName,
  );
}
