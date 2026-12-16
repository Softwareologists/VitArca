import 'package:equatable/equatable.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';

enum TrendTimeRange {
  sixMonths('6M'),
  oneYear('1Y'),
  twoYears('2Y'),
  all('All');

  const TrendTimeRange(this.label);

  final String label;
}

enum TrendFilterMode { all, outOfRange }

enum TrendMetricKind { numeric, graded, qualitative, unconvertibleOnly }

enum TrendPointStatus {
  normal,
  high,
  low,
  criticalHigh,
  criticalLow,
  noRange;

  bool get isAbnormal => switch (this) {
    TrendPointStatus.high ||
    TrendPointStatus.low ||
    TrendPointStatus.criticalHigh ||
    TrendPointStatus.criticalLow => true,
    TrendPointStatus.normal || TrendPointStatus.noRange => false,
  };

  bool get isHigh =>
      this == TrendPointStatus.high || this == TrendPointStatus.criticalHigh;

  bool get isLow =>
      this == TrendPointStatus.low || this == TrendPointStatus.criticalLow;
}

class TrendSparkPoint extends Equatable {
  const TrendSparkPoint({
    required this.x,
    required this.value,
    required this.status,
    this.refLow,
    this.refHigh,
  });

  final double x;
  final double value;
  final double? refLow;
  final double? refHigh;
  final TrendPointStatus status;

  @override
  List<Object?> get props => [x, value, refLow, refHigh, status];
}

class TrendQualitativeChip extends Equatable {
  const TrendQualitativeChip({
    required this.label,
    required this.date,
    required this.isFlagged,
  });

  final String label;
  final DateTime date;
  final bool isFlagged;

  @override
  List<Object?> get props => [label, date, isFlagged];
}

class TrendMetricCardData extends Equatable {
  const TrendMetricCardData({
    required this.canonicalCode,
    required this.displayName,
    required this.panelName,
    required this.kind,
    required this.formattedLatestValue,
    required this.latestDate,
    required this.readingCount,
    required this.isFlagged,
    required this.isSingleReading,
    this.latestUnit,
    this.latestInterpretation,
    this.sparkPoints = const [],
    this.qualitativeChips = const [],
    this.gradeLabels,
  });

  final String canonicalCode;
  final String displayName;
  final String panelName;
  final TrendMetricKind kind;
  final String formattedLatestValue;
  final String? latestUnit;
  final ObservationInterpretation? latestInterpretation;
  final DateTime latestDate;
  final int readingCount;
  final bool isFlagged;
  final bool isSingleReading;
  final List<TrendSparkPoint> sparkPoints;
  final List<TrendQualitativeChip> qualitativeChips;
  final List<String>? gradeLabels;

  @override
  List<Object?> get props => [
    canonicalCode,
    displayName,
    panelName,
    kind,
    formattedLatestValue,
    latestUnit,
    latestInterpretation,
    latestDate,
    readingCount,
    isFlagged,
    isSingleReading,
    sparkPoints,
    qualitativeChips,
    gradeLabels,
  ];
}

class TrendPanelGroup extends Equatable {
  const TrendPanelGroup({required this.panelName, required this.metrics});

  final String panelName;
  final List<TrendMetricCardData> metrics;

  @override
  List<Object?> get props => [panelName, metrics];
}

class TrendsOverviewData extends Equatable {
  const TrendsOverviewData({
    required this.panels,
    required this.totalMetricCount,
    required this.flaggedMetricCount,
  });

  final List<TrendPanelGroup> panels;
  final int totalMetricCount;
  final int flaggedMetricCount;

  bool get isEmpty => totalMetricCount == 0;

  @override
  List<Object?> get props => [panels, totalMetricCount, flaggedMetricCount];
}

class TrendDataPoint extends Equatable {
  const TrendDataPoint({
    required this.observationId,
    required this.date,
    required this.value,
    required this.formattedValue,
    required this.unit,
    required this.status,
    required this.sourceType,
    required this.sourceName,
    required this.wasConverted,
    required this.reportedDisplay,
    this.refLow,
    this.refHigh,
    this.labRangeDisplay,
    this.reportId,
    this.reportTitle,
    this.interpretation,
  });

  final String observationId;
  final DateTime date;
  final double value;
  final String formattedValue;
  final String unit;
  final double? refLow;
  final double? refHigh;
  final TrendPointStatus status;
  final RecordSourceType sourceType;
  final String sourceName;
  final bool wasConverted;
  final String reportedDisplay;
  final String? labRangeDisplay;
  final String? reportId;
  final String? reportTitle;
  final ObservationInterpretation? interpretation;

  double get x => date.millisecondsSinceEpoch.toDouble();

  @override
  List<Object?> get props => [
    observationId,
    date,
    value,
    formattedValue,
    unit,
    refLow,
    refHigh,
    status,
    sourceType,
    sourceName,
    wasConverted,
    reportedDisplay,
    labRangeDisplay,
    reportId,
    reportTitle,
    interpretation,
  ];
}

class QualitativeTrendReading extends Equatable {
  const QualitativeTrendReading({
    required this.observationId,
    required this.date,
    required this.valueText,
    required this.sourceType,
    required this.sourceName,
    required this.isFlagged,
    this.expectedText,
    this.reportId,
    this.reportTitle,
    this.interpretation,
  });

  final String observationId;
  final DateTime date;
  final String valueText;
  final RecordSourceType sourceType;
  final String sourceName;
  final bool isFlagged;
  final String? expectedText;
  final String? reportId;
  final String? reportTitle;
  final ObservationInterpretation? interpretation;

  @override
  List<Object?> get props => [
    observationId,
    date,
    valueText,
    sourceType,
    sourceName,
    isFlagged,
    expectedText,
    reportId,
    reportTitle,
    interpretation,
  ];
}

class UnplottedTrendReading extends Equatable {
  const UnplottedTrendReading({
    required this.observationId,
    required this.date,
    required this.rawValueDisplay,
    required this.reason,
    required this.sourceType,
    required this.sourceName,
    this.reportId,
    this.reportTitle,
  });

  final String observationId;
  final DateTime date;
  final String rawValueDisplay;
  final String reason;
  final RecordSourceType sourceType;
  final String sourceName;
  final String? reportId;
  final String? reportTitle;

  @override
  List<Object?> get props => [
    observationId,
    date,
    rawValueDisplay,
    reason,
    sourceType,
    sourceName,
    reportId,
    reportTitle,
  ];
}

class ReferenceBandSegment extends Equatable {
  const ReferenceBandSegment({
    required this.xStart,
    required this.xEnd,
    this.low,
    this.high,
    required this.hasLow,
    required this.hasHigh,
  });

  final double xStart;
  final double xEnd;
  final double? low;
  final double? high;
  final bool hasLow;
  final bool hasHigh;

  bool get hasBand => low != null && high != null;

  @override
  List<Object?> get props => [xStart, xEnd, low, high, hasLow, hasHigh];
}

class MetricTrendDetail extends Equatable {
  const MetricTrendDetail({
    required this.canonicalCode,
    required this.displayName,
    required this.panelName,
    required this.kind,
    required this.activeUnit,
    required this.availableUnits,
    required this.timeRange,
    required this.allPoints,
    required this.visiblePoints,
    required this.qualitativeReadings,
    required this.unplottedReadings,
    required this.bandSegments,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.yInterval,
    required this.distinctSourceCount,
    required this.hasMixedUnitSources,
    this.formattedDelta,
    this.previousDate,
    this.deltaPositive,
    this.latestRangeLabel,
    this.gradeLabels,
  });

  final String canonicalCode;
  final String displayName;
  final String panelName;
  final TrendMetricKind kind;
  final String activeUnit;
  final List<String> availableUnits;
  final TrendTimeRange timeRange;
  final List<TrendDataPoint> allPoints;
  final List<TrendDataPoint> visiblePoints;
  final List<QualitativeTrendReading> qualitativeReadings;
  final List<UnplottedTrendReading> unplottedReadings;
  final List<ReferenceBandSegment> bandSegments;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double yInterval;
  final int distinctSourceCount;
  final bool hasMixedUnitSources;
  final String? formattedDelta;
  final DateTime? previousDate;
  final bool? deltaPositive;
  final String? latestRangeLabel;
  final List<String>? gradeLabels;

  TrendDataPoint? get latestPoint =>
      allPoints.isNotEmpty ? allPoints.last : null;

  bool get isSingleReading => allPoints.length == 1;

  bool get hasAnyReferenceRange =>
      visiblePoints.any((p) => p.refLow != null || p.refHigh != null);

  int get totalReadingCount =>
      allPoints.length + qualitativeReadings.length + unplottedReadings.length;

  @override
  List<Object?> get props => [
    canonicalCode,
    displayName,
    panelName,
    kind,
    activeUnit,
    availableUnits,
    timeRange,
    allPoints,
    visiblePoints,
    qualitativeReadings,
    unplottedReadings,
    bandSegments,
    minX,
    maxX,
    minY,
    maxY,
    yInterval,
    distinctSourceCount,
    hasMixedUnitSources,
    formattedDelta,
    previousDate,
    deltaPositive,
    latestRangeLabel,
    gradeLabels,
  ];
}
