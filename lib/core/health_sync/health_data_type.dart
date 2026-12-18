import 'package:equatable/equatable.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';

enum HealthAggregation { none, dailySum, dailyAverage }

class HealthDedupPolicy extends Equatable {
  const HealthDedupPolicy({
    this.timeTolerance = const Duration(minutes: 1),
    this.relativeValueTolerance = 0.02,
  });

  final Duration timeTolerance;
  final double relativeValueTolerance;

  @override
  List<Object?> get props => [timeTolerance, relativeValueTolerance];
}

class HealthDataType extends Equatable {
  const HealthDataType({
    required this.id,
    required this.displayName,
    required this.platformKey,
    required this.loincCode,
    required this.metricName,
    required this.unit,
    this.codeSystem = MetricNormalizer.loincSystem,
    this.groupLabel,
    this.category = 'vital-signs',
    this.aggregation = HealthAggregation.none,
    this.supportsExport = true,
    this.platforms = const {
      HealthPlatform.healthConnect,
      HealthPlatform.healthKit,
    },
    this.dedup = const HealthDedupPolicy(),
  });

  final String id;
  final String displayName;

  /// Identifier the native bridge understands; types that share a key are
  /// read, permissioned, and toggled together (e.g. systolic + diastolic).
  final String platformKey;
  final String loincCode;
  final String metricName;
  final String unit;

  /// The system [loincCode] belongs to; a local system marks a metric with
  /// no published LOINC code.
  final String codeSystem;
  final String? groupLabel;
  final String category;
  final HealthAggregation aggregation;
  final bool supportsExport;
  final Set<HealthPlatform> platforms;
  final HealthDedupPolicy dedup;

  String get label => groupLabel ?? displayName;

  @override
  List<Object?> get props => [
    id,
    displayName,
    platformKey,
    loincCode,
    metricName,
    unit,
    codeSystem,
    groupLabel,
    category,
    aggregation,
    supportsExport,
    platforms,
    dedup,
  ];
}
