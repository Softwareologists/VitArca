import 'package:equatable/equatable.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';

class TimeRange extends Equatable {
  const TimeRange({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);

  @override
  List<Object?> get props => [start, end];
}

class ContextLine extends Equatable {
  const ContextLine({
    required this.metricId,
    required this.label,
    required this.formattedValue,
    required this.window,
  });

  final String metricId;
  final String label;
  final String formattedValue;
  final String window;

  @override
  List<Object?> get props => [metricId, label, formattedValue, window];
}

/// An empty [lines] list means the card stays hidden.
class AroundThisTest extends Equatable {
  const AroundThisTest({this.lines = const []});

  final List<ContextLine> lines;

  @override
  List<Object?> get props => [lines];
}

class HbA1cComparison extends Equatable {
  const HbA1cComparison({
    required this.hba1cPercent,
    required this.eagMgDl,
    required this.homeAverageMgDl,
    required this.homeDays,
    required this.exceedsMargin,
  });

  final double hba1cPercent;
  final double eagMgDl;
  final double homeAverageMgDl;
  final int homeDays;
  final bool exceedsMargin;

  @override
  List<Object?> get props => [
    hba1cPercent,
    eagMgDl,
    homeAverageMgDl,
    homeDays,
    exceedsMargin,
  ];
}

class LabChangeContext extends Equatable {
  const LabChangeContext({
    required this.previous,
    required this.latest,
    this.weightPrevious,
    this.weightLatest,
    this.stepsPrevious,
    this.stepsLatest,
  });

  final IndexedObservation previous;
  final IndexedObservation latest;
  final ContextLine? weightPrevious;
  final ContextLine? weightLatest;
  final ContextLine? stepsPrevious;
  final ContextLine? stepsLatest;

  @override
  List<Object?> get props => [
    previous,
    latest,
    weightPrevious,
    weightLatest,
    stepsPrevious,
    stepsLatest,
  ];
}

class MetricPeriodStats extends Equatable {
  const MetricPeriodStats({
    required this.metricId,
    required this.average,
    required this.min,
    required this.max,
    required this.days,
    required this.unit,
  });

  final String metricId;
  final double average;
  final double min;
  final double max;
  final int days;
  final String unit;

  @override
  List<Object?> get props => [metricId, average, min, max, days, unit];
}

class MetricGap extends Equatable {
  const MetricGap({required this.metricId, required this.lastReading});

  final String metricId;
  final DateTime lastReading;

  @override
  List<Object?> get props => [metricId, lastReading];
}

class BetweenVisits extends Equatable {
  const BetweenVisits({this.metrics = const [], this.gaps = const []});

  final List<MetricPeriodStats> metrics;
  final List<MetricGap> gaps;

  @override
  List<Object?> get props => [metrics, gaps];
}

class OverlayPoint extends Equatable {
  const OverlayPoint({required this.day, required this.value});

  final DateTime day;
  final double value;

  @override
  List<Object?> get props => [day, value];
}

/// One home metric as a daily series in the profile's preferred unit.
class OverlaySeries extends Equatable {
  const OverlaySeries({
    required this.metricId,
    required this.label,
    required this.unit,
    required this.points,
  });

  final String metricId;
  final String label;
  final String unit;
  final List<OverlayPoint> points;

  @override
  List<Object?> get props => [metricId, label, unit, points];
}
