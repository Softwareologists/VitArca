import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/fhir/fhir_providers.dart';
import 'package:open_health/core/normalization/metric_display_formatter.dart';
import 'package:open_health/core/normalization/unit_preferences.dart';
import 'package:open_health/core/utils/result.dart';

final unitPreferencesRepositoryPortProvider =
    Provider<UnitPreferencesRepository?>((ref) => null);

final deviceDefaultUnitSystemProvider = Provider<UnitSystem>((ref) {
  final countryCode = PlatformDispatcher.instance.locale.countryCode;
  return UnitPreferences.defaultSystemForCountryCode(countryCode);
});

class UnitPreferencesController extends AsyncNotifier<UnitPreferences> {
  @override
  Future<UnitPreferences> build() async {
    final fallback = ref.watch(deviceDefaultUnitSystemProvider);
    final repo = ref.watch(unitPreferencesRepositoryPortProvider);
    if (repo == null) {
      return UnitPreferences(defaultSystem: fallback);
    }
    final result = await repo.load();
    return result.when(
      success: (loaded) => loaded ?? UnitPreferences(defaultSystem: fallback),
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> setDefaultSystem(UnitSystem system) async {
    final current =
        state.valueOrNull ??
        UnitPreferences(
          defaultSystem: ref.read(deviceDefaultUnitSystemProvider),
        );
    final updated = current.withDefaultSystem(system);
    return _persist(updated);
  }

  Future<Result<void>> setMetricUnit(String canonicalCode, String unit) async {
    final current =
        state.valueOrNull ??
        UnitPreferences(
          defaultSystem: ref.read(deviceDefaultUnitSystemProvider),
        );
    final updated = current.withMetricOverride(canonicalCode, unit);
    return _persist(updated);
  }

  Future<Result<void>> clearMetricOverride(String canonicalCode) async {
    final current =
        state.valueOrNull ??
        UnitPreferences(
          defaultSystem: ref.read(deviceDefaultUnitSystemProvider),
        );
    final updated = current.withoutMetricOverride(canonicalCode);
    return _persist(updated);
  }

  Future<Result<void>> clearAllOverrides() async {
    final current =
        state.valueOrNull ??
        UnitPreferences(
          defaultSystem: ref.read(deviceDefaultUnitSystemProvider),
        );
    final updated = current.clearOverrides();
    return _persist(updated);
  }

  Future<Result<void>> _persist(UnitPreferences updated) async {
    state = AsyncData(updated);
    final repo = ref.read(unitPreferencesRepositoryPortProvider);
    if (repo == null) {
      return const Success(null);
    }
    final result = await repo.save(updated);
    if (result is Failure<void>) {
      return result;
    }
    return const Success(null);
  }
}

final unitPreferencesControllerProvider =
    AsyncNotifierProvider<UnitPreferencesController, UnitPreferences>(
      UnitPreferencesController.new,
    );

final effectiveUnitPreferencesProvider = Provider<UnitPreferences>((ref) {
  final fallback = ref.watch(deviceDefaultUnitSystemProvider);
  return ref.watch(unitPreferencesControllerProvider).valueOrNull ??
      UnitPreferences(defaultSystem: fallback);
});

final metricDisplayFormatterProvider = Provider<MetricDisplayFormatter>(
  (ref) => MetricDisplayFormatter(ref.watch(metricNormalizerProvider)),
);
