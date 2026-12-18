import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/health_sync/health_data_type.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/utils/result.dart';

const String menstrualPeriodLoincCode = '8665-2';

/// Imported codes that feed insights only and never get a trend card.
const Set<String> nonTrendMetricCodes = {menstrualPeriodLoincCode};

class HealthDataTypeRegistry {
  HealthDataTypeRegistry([Iterable<HealthDataType> types = const []]) {
    for (final type in types) {
      final result = register(type);
      if (result is Failure<void>) throw ArgumentError(result.error.message);
    }
  }

  factory HealthDataTypeRegistry.standard() =>
      HealthDataTypeRegistry(standardTypes);

  static const List<HealthDataType> standardTypes = [
    HealthDataType(
      id: 'heart_rate',
      displayName: 'Heart rate (daily average)',
      groupLabel: 'Heart rate',
      platformKey: 'HeartRate',
      loincCode: '8867-4',
      metricName: 'Heart Rate',
      unit: '/min',
      aggregation: HealthAggregation.dailyAverage,
      supportsExport: false,
      dedup: HealthDedupPolicy(
        timeTolerance: Duration(minutes: 1),
        relativeValueTolerance: 0.03,
      ),
    ),
    HealthDataType(
      id: 'blood_pressure_systolic',
      displayName: 'Systolic blood pressure',
      groupLabel: 'Blood pressure',
      platformKey: 'BloodPressure',
      loincCode: '8480-6',
      metricName: 'Systolic Blood Pressure',
      unit: 'mm[Hg]',
      dedup: HealthDedupPolicy(relativeValueTolerance: 0.01),
    ),
    HealthDataType(
      id: 'blood_pressure_diastolic',
      displayName: 'Diastolic blood pressure',
      groupLabel: 'Blood pressure',
      platformKey: 'BloodPressure',
      loincCode: '8462-4',
      metricName: 'Diastolic Blood Pressure',
      unit: 'mm[Hg]',
      dedup: HealthDedupPolicy(relativeValueTolerance: 0.01),
    ),
    HealthDataType(
      id: 'body_weight',
      displayName: 'Body weight',
      platformKey: 'Weight',
      loincCode: '29463-7',
      metricName: 'Body Weight',
      unit: 'kg',
      dedup: HealthDedupPolicy(relativeValueTolerance: 0.005),
    ),
    HealthDataType(
      id: 'steps',
      displayName: 'Steps (daily total)',
      groupLabel: 'Steps',
      platformKey: 'Steps',
      loincCode: '41950-7',
      metricName: 'Step Count',
      unit: 'steps',
      category: 'activity',
      aggregation: HealthAggregation.dailySum,
      supportsExport: false,
    ),
    HealthDataType(
      id: 'blood_glucose',
      displayName: 'Blood glucose',
      platformKey: 'BloodGlucose',
      loincCode: '2345-7',
      metricName: 'Fasting Glucose',
      unit: 'mg/dL',
      category: 'laboratory',
      dedup: HealthDedupPolicy(relativeValueTolerance: 0.01),
    ),
    HealthDataType(
      id: 'oxygen_saturation',
      displayName: 'Oxygen saturation',
      platformKey: 'OxygenSaturation',
      loincCode: '59408-5',
      metricName: 'Oxygen Saturation',
      unit: '%',
      dedup: HealthDedupPolicy(relativeValueTolerance: 0.01),
    ),
    HealthDataType(
      id: 'respiratory_rate',
      displayName: 'Respiratory rate',
      platformKey: 'RespiratoryRate',
      loincCode: '9279-1',
      metricName: 'Respiratory Rate',
      unit: '/min',
    ),
    HealthDataType(
      id: 'resting_heart_rate',
      displayName: 'Resting heart rate',
      platformKey: 'RestingHeartRate',
      loincCode: '40443-4',
      metricName: 'Resting Heart Rate',
      unit: '/min',
      supportsExport: false,
    ),
    HealthDataType(
      id: 'hrv_rmssd',
      displayName: 'Heart rate variability (RMSSD)',
      groupLabel: 'Heart rate variability',
      platformKey: 'HeartRateVariability',
      loincCode: 'hrv-rmssd',
      codeSystem: MetricNormalizer.localMetricSystem,
      metricName: 'Heart Rate Variability (RMSSD)',
      unit: 'ms',
      platforms: {HealthPlatform.healthConnect},
      supportsExport: false,
    ),
    HealthDataType(
      id: 'hrv_sdnn',
      displayName: 'Heart rate variability (SDNN)',
      groupLabel: 'Heart rate variability',
      platformKey: 'HeartRateVariability',
      loincCode: '112429-6',
      metricName: 'Heart Rate Variability (SDNN)',
      unit: 'ms',
      platforms: {HealthPlatform.healthKit},
      supportsExport: false,
    ),
    HealthDataType(
      id: 'sleep_duration',
      displayName: 'Sleep duration',
      platformKey: 'Sleep',
      loincCode: '93832-4',
      metricName: 'Sleep Duration',
      unit: 'min',
      category: 'activity',
      dedup: HealthDedupPolicy(timeTolerance: Duration.zero),
      supportsExport: false,
    ),
    HealthDataType(
      id: 'exercise_minutes',
      displayName: 'Exercise minutes',
      platformKey: 'Exercise',
      loincCode: '55411-3',
      metricName: 'Exercise Duration',
      unit: 'min',
      category: 'activity',
      dedup: HealthDedupPolicy(timeTolerance: Duration.zero),
      supportsExport: false,
    ),
    HealthDataType(
      id: 'body_height',
      displayName: 'Height',
      platformKey: 'Height',
      loincCode: '8302-2',
      metricName: 'Body Height',
      unit: 'cm',
      supportsExport: false,
    ),
    HealthDataType(
      id: 'body_fat',
      displayName: 'Body fat',
      platformKey: 'BodyFat',
      loincCode: '41982-0',
      metricName: 'Body Fat Percentage',
      unit: '%',
      supportsExport: false,
    ),
    HealthDataType(
      id: 'menstrual_period',
      displayName: 'Menstrual cycle',
      platformKey: 'Menstruation',
      loincCode: menstrualPeriodLoincCode,
      metricName: 'Menstrual Period Start',
      unit: '1',
      supportsExport: false,
    ),
  ];

  final Map<String, HealthDataType> _byId = {};

  Result<void> register(HealthDataType type) {
    if (type.id.trim().isEmpty || type.platformKey.trim().isEmpty) {
      return const Failure(
        ValidationFailure('Health data types need an id and a platform key.'),
      );
    }
    if (_byId.containsKey(type.id)) {
      return Failure(
        ValidationFailure(
          'Health data type "${type.id}" is already registered.',
        ),
      );
    }
    final clash = _byId.values
        .where((t) => t.loincCode == type.loincCode)
        .firstOrNull;
    if (clash != null) {
      return Failure(
        ValidationFailure(
          'LOINC ${type.loincCode} is already mapped by "${clash.id}".',
        ),
      );
    }
    _byId[type.id] = type;
    return const Success(null);
  }

  List<HealthDataType> get all => List.unmodifiable(_byId.values);

  HealthDataType? byId(String id) => _byId[id];

  HealthDataType? byLoinc(String loincCode) =>
      _byId.values.where((t) => t.loincCode == loincCode).firstOrNull;

  List<HealthDataType> typesForKey(
    HealthPlatform platform,
    String platformKey,
  ) {
    return _byId.values
        .where(
          (t) => t.platformKey == platformKey && t.platforms.contains(platform),
        )
        .toList(growable: false);
  }

  /// Platform keys (insertion ordered) supported on [platform].
  List<String> platformKeysFor(HealthPlatform platform) {
    final keys = <String>[];
    for (final type in _byId.values) {
      if (type.platforms.contains(platform) &&
          !keys.contains(type.platformKey)) {
        keys.add(type.platformKey);
      }
    }
    return keys;
  }

  bool keySupportsExport(HealthPlatform platform, String platformKey) {
    final types = typesForKey(platform, platformKey);
    return types.isNotEmpty && types.every((t) => t.supportsExport);
  }

  String labelForKey(HealthPlatform platform, String platformKey) {
    final types = typesForKey(platform, platformKey);
    return types.isEmpty ? platformKey : types.first.label;
  }
}
