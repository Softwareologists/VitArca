import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_port_providers.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/features/trends/domain/trend_models.dart';
import 'package:vitarca/features/trends/domain/trends_service.dart';

final trendsNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final trendsServiceProvider = Provider<TrendsService>(
  (ref) => TrendsService(
    recordRepository: ref.watch(fhirRecordRepositoryPortProvider),
    metricNormalizer: ref.watch(metricNormalizerProvider),
    formatter: ref.watch(metricDisplayFormatterProvider),
    knowledgeBase: ref.watch(loincKnowledgeBaseProvider).value,
    nowProvider: ref.watch(trendsNowProvider),
  ),
);

class TrendsFilterNotifier extends Notifier<TrendFilterMode> {
  TrendsFilterNotifier(this.profileId);

  final String profileId;

  @override
  TrendFilterMode build() => TrendFilterMode.all;

  void setFilter(TrendFilterMode mode) {
    state = mode;
  }
}

final trendsFilterProvider =
    NotifierProvider.family<TrendsFilterNotifier, TrendFilterMode, String>(
      TrendsFilterNotifier.new,
    );

final trendsOverviewProvider =
    FutureProvider.family<TrendsOverviewData, String>((ref, profileId) async {
      final service = ref.watch(trendsServiceProvider);
      final preferences = ref.watch(effectiveUnitPreferencesProvider);
      final filter = ref.watch(trendsFilterProvider(profileId));
      final result = await service.loadTrendsOverview(
        profileId: profileId,
        preferences: preferences,
        filter: filter,
      );
      return result.when(
        success: (data) => data,
        failure: (error) => throw error,
      );
    });

typedef MetricTrendDetailArgs = ({
  String profileId,
  String canonicalCode,
  TrendTimeRange range,
});

final metricTrendDetailProvider =
    FutureProvider.family<MetricTrendDetail?, MetricTrendDetailArgs>((
      ref,
      args,
    ) async {
      final service = ref.watch(trendsServiceProvider);
      final preferences = ref.watch(effectiveUnitPreferencesProvider);
      final result = await service.loadMetricDetail(
        profileId: args.profileId,
        canonicalCode: args.canonicalCode,
        preferences: preferences,
        range: args.range,
      );
      return result.when(
        success: (detail) => detail,
        failure: (error) => throw error,
      );
    });
