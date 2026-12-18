import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_port_providers.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/insights/domain/health_insight_models.dart';
import 'package:vitarca/features/insights/domain/health_insights_service.dart';
import 'package:vitarca/features/insights/domain/home_readings.dart';

const Set<String> hba1cCodes = {'4548-4', '17856-6'};

final healthInsightsServicePortProvider = Provider<HealthInsightsService>(
  (ref) => HealthInsightsService(
    recordRepository: ref.watch(fhirRecordRepositoryPortProvider),
    formatter: ref.watch(metricDisplayFormatterProvider),
    preferences: ref.watch(effectiveUnitPreferencesProvider),
  ),
);

/// An insight with missing data or a failing read is hidden, never an error.
T? _valueOrNull<T>(Result<T?> result) =>
    result is Success<T?> ? result.value : null;

typedef AroundThisTestArgs = ({
  String profileId,
  DateTime drawDate,
  bool includeCycleDay,
});

final aroundThisTestProvider =
    FutureProvider.family<AroundThisTest, AroundThisTestArgs>((
      ref,
      args,
    ) async {
      final result = await ref
          .watch(healthInsightsServicePortProvider)
          .aroundThisTest(
            profileId: args.profileId,
            drawDate: args.drawDate,
            includeCycleDay: args.includeCycleDay,
          );
      return _valueOrNull(result) ?? const AroundThisTest();
    });

typedef ReportHba1cArgs = ({String profileId, IndexedObservation hba1c});

final reportHba1cComparisonProvider =
    FutureProvider.family<HbA1cComparison?, ReportHba1cArgs>((ref, args) async {
      final result = await ref
          .watch(healthInsightsServicePortProvider)
          .hba1cComparison(profileId: args.profileId, hba1c: args.hba1c);
      return _valueOrNull(result);
    });

final latestHba1cComparisonProvider =
    FutureProvider.family<HbA1cComparison?, String>((ref, profileId) async {
      final loaded = await ref
          .watch(fhirRecordRepositoryPortProvider)
          .listObservationsForProfile(profileId);
      final all = _valueOrNull(loaded);
      if (all == null) return null;
      final results = [
        for (final item in all)
          if (hba1cCodes.contains(item.canonicalCode) &&
              !HomeReadings.isHomeSource(
                item.observation.provenance.sourceType,
              ))
            item,
      ]..sort((a, b) => readingTime(a).compareTo(readingTime(b)));
      if (results.isEmpty) return null;
      final comparison = await ref
          .watch(healthInsightsServicePortProvider)
          .hba1cComparison(profileId: profileId, hba1c: results.last);
      return _valueOrNull(comparison);
    });

typedef LabChangeArgs = ({String profileId, String canonicalCode});

final labChangeContextProvider =
    FutureProvider.family<LabChangeContext?, LabChangeArgs>((ref, args) async {
      final result = await ref
          .watch(healthInsightsServicePortProvider)
          .labChangeContext(
            profileId: args.profileId,
            canonicalCode: args.canonicalCode,
          );
      return _valueOrNull(result);
    });

typedef OverlayRangeArgs = ({String profileId, int startMs, int endMs});

final overlayMetricIdsProvider =
    FutureProvider.family<List<String>, OverlayRangeArgs>((ref, args) async {
      final result = await ref
          .watch(healthInsightsServicePortProvider)
          .overlayMetricIds(
            profileId: args.profileId,
            start: DateTime.fromMillisecondsSinceEpoch(args.startMs),
            end: DateTime.fromMillisecondsSinceEpoch(args.endMs),
          );
      return _valueOrNull(result) ?? const [];
    });

typedef OverlaySeriesArgs = ({
  String profileId,
  String metricId,
  int startMs,
  int endMs,
});

final overlaySeriesProvider =
    FutureProvider.family<OverlaySeries?, OverlaySeriesArgs>((ref, args) async {
      final result = await ref
          .watch(healthInsightsServicePortProvider)
          .overlaySeries(
            profileId: args.profileId,
            metricId: args.metricId,
            start: DateTime.fromMillisecondsSinceEpoch(args.startMs),
            end: DateTime.fromMillisecondsSinceEpoch(args.endMs),
          );
      return _valueOrNull(result);
    });
