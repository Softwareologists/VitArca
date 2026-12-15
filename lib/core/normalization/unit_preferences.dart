import 'package:equatable/equatable.dart';
import 'package:open_health/core/normalization/metric_catalog.dart';
import 'package:open_health/core/utils/result.dart';

enum UnitSystem {
  conventional('conventional', 'Conventional (US)'),
  si('si', 'SI (International)');

  const UnitSystem(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static UnitSystem fromWire(String raw) {
    for (final value in UnitSystem.values) {
      if (value.wireValue == raw) return value;
    }
    return UnitSystem.conventional;
  }
}

class UnitPreferences extends Equatable {
  const UnitPreferences({
    required this.defaultSystem,
    this.metricUnitOverrides = const {},
  });

  factory UnitPreferences.fromJson(
    Map<String, Object?> json, {
    required UnitSystem fallbackSystem,
  }) {
    final rawSystem = json['defaultSystem'];
    final system = rawSystem is String
        ? UnitSystem.fromWire(rawSystem)
        : fallbackSystem;

    final overrides = <String, String>{};
    final rawOverrides = json['metricUnitOverrides'];
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is String && val is String && val.trim().isNotEmpty) {
          overrides[key.toLowerCase()] = val.trim();
        }
      }
    }

    return UnitPreferences(
      defaultSystem: system,
      metricUnitOverrides: Map<String, String>.unmodifiable(overrides),
    );
  }

  final UnitSystem defaultSystem;
  final Map<String, String> metricUnitOverrides;

  static UnitSystem defaultSystemForCountryCode(String? countryCode) {
    if (countryCode != null && countryCode.trim().toUpperCase() == 'US') {
      return UnitSystem.conventional;
    }
    return UnitSystem.si;
  }

  String preferredUnitFor(MetricDefinition definition) {
    final override = metricUnitOverrides[definition.loincCode.toLowerCase()];
    if (override != null && definition.supportedUnits.contains(override)) {
      return override;
    }
    return definition.unitForSystem(defaultSystem);
  }

  String? overrideForCode(String canonicalCode) {
    return metricUnitOverrides[canonicalCode.toLowerCase()];
  }

  UnitPreferences withDefaultSystem(UnitSystem system) {
    return UnitPreferences(
      defaultSystem: system,
      metricUnitOverrides: metricUnitOverrides,
    );
  }

  UnitPreferences withMetricOverride(String canonicalCode, String unit) {
    final updated = Map<String, String>.from(metricUnitOverrides);
    updated[canonicalCode.toLowerCase()] = unit;
    return UnitPreferences(
      defaultSystem: defaultSystem,
      metricUnitOverrides: Map<String, String>.unmodifiable(updated),
    );
  }

  UnitPreferences withoutMetricOverride(String canonicalCode) {
    final updated = Map<String, String>.from(metricUnitOverrides);
    updated.remove(canonicalCode.toLowerCase());
    return UnitPreferences(
      defaultSystem: defaultSystem,
      metricUnitOverrides: Map<String, String>.unmodifiable(updated),
    );
  }

  UnitPreferences clearOverrides() {
    return UnitPreferences(defaultSystem: defaultSystem);
  }

  Map<String, Object?> toJson() => {
    'defaultSystem': defaultSystem.wireValue,
    'metricUnitOverrides': metricUnitOverrides,
  };

  @override
  List<Object?> get props => [defaultSystem, metricUnitOverrides];
}

abstract class UnitPreferencesRepository {
  Future<Result<UnitPreferences?>> load();

  Future<Result<void>> save(UnitPreferences preferences);
}
