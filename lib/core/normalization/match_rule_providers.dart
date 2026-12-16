import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/normalization/match_rule_repository.dart';
import 'package:vitarca/core/normalization/match_rule_service.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/core/utils/result.dart';

final matchRuleServiceProvider = Provider<MatchRuleService>((ref) {
  final records = ref.watch(fhirRecordRepositoryProvider);
  return MatchRuleService(
    repository: MatchRuleRepository(ref.watch(appDatabaseProvider)),
    normalizer: ref.watch(metricNormalizerProvider),
    reindex: ({normalizedLabel}) async => records is DriftFhirRecordRepository
        ? records.reindexObservationsFromFhirBlobs(
            normalizedLabel: normalizedLabel,
          )
        : const Success(0),
  );
});

final matchRulesProvider = FutureProvider.autoDispose<List<MatchRule>>((
  ref,
) async {
  final result = await ref.watch(matchRuleServiceProvider).listRules();
  return result.when(
    success: (rules) => rules,
    failure: (error) => throw error,
  );
});
