import 'dart:math' as math;

import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/health_sync/health_data_type.dart';

class HealthRecordDeduplicator {
  const HealthRecordDeduplicator();

  /// Two samples are the same real-world measurement when they land within
  /// the type's time tolerance and agree on the normalized value.
  bool isDuplicate({
    required HealthDedupPolicy policy,
    required DateTime time,
    required double? normalizedValue,
    required ObservationSummary existing,
  }) {
    final existingValue = existing.normalizedValue;
    if (normalizedValue == null || existingValue == null) return false;
    final gap = time.difference(existing.effectiveDate).abs();
    if (gap > policy.timeTolerance) return false;
    final scale = math.max(normalizedValue.abs(), existingValue.abs());
    if (scale == 0) return true;
    return (normalizedValue - existingValue).abs() <=
        scale * policy.relativeValueTolerance;
  }
}
