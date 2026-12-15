import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';

enum PdfReportMode {
  latestSnapshot('Latest Snapshot'),
  trendSummary('Trend Summary');

  const PdfReportMode(this.label);

  final String label;
}

enum PdfReportDateRange {
  last30Days('30 Days'),
  last90Days('90 Days'),
  last12Months('12 Months'),
  allTime('All Time'),
  custom('Custom');

  const PdfReportDateRange(this.label);

  final String label;
}

class PdfReportFilter extends Equatable {
  const PdfReportFilter({
    required this.profileId,
    this.mode = PdfReportMode.latestSnapshot,
    this.dateRange = PdfReportDateRange.last12Months,
    this.customStart,
    this.customEnd,
    this.includedSourceTypes = const {},
    this.includedCanonicalCodes = const {},
    this.includeOutOfRangeOnly = false,
  });

  final String profileId;
  final PdfReportMode mode;
  final PdfReportDateRange dateRange;
  final DateTime? customStart;
  final DateTime? customEnd;
  final Set<RecordSourceType> includedSourceTypes;
  final Set<String> includedCanonicalCodes;
  final bool includeOutOfRangeOnly;

  PdfReportFilter copyWith({
    String? profileId,
    PdfReportMode? mode,
    PdfReportDateRange? dateRange,
    DateTime? customStart,
    bool clearCustomStart = false,
    DateTime? customEnd,
    bool clearCustomEnd = false,
    Set<RecordSourceType>? includedSourceTypes,
    Set<String>? includedCanonicalCodes,
    bool? includeOutOfRangeOnly,
  }) {
    return PdfReportFilter(
      profileId: profileId ?? this.profileId,
      mode: mode ?? this.mode,
      dateRange: dateRange ?? this.dateRange,
      customStart: clearCustomStart ? null : (customStart ?? this.customStart),
      customEnd: clearCustomEnd ? null : (customEnd ?? this.customEnd),
      includedSourceTypes: includedSourceTypes ?? this.includedSourceTypes,
      includedCanonicalCodes:
          includedCanonicalCodes ?? this.includedCanonicalCodes,
      includeOutOfRangeOnly:
          includeOutOfRangeOnly ?? this.includeOutOfRangeOnly,
    );
  }

  @override
  List<Object?> get props => [
    profileId,
    mode,
    dateRange,
    customStart,
    customEnd,
    includedSourceTypes,
    includedCanonicalCodes,
    includeOutOfRangeOnly,
  ];
}

class PdfReportSourceSummary extends Equatable {
  const PdfReportSourceSummary({
    required this.sourceType,
    required this.sourceName,
    required this.readingCount,
    required this.earliestDate,
    required this.latestDate,
  });

  final RecordSourceType sourceType;
  final String sourceName;
  final int readingCount;
  final DateTime earliestDate;
  final DateTime latestDate;

  @override
  List<Object?> get props => [
    sourceType,
    sourceName,
    readingCount,
    earliestDate,
    latestDate,
  ];
}

class PdfReportPoint extends Equatable {
  const PdfReportPoint({
    required this.observationId,
    required this.date,
    required this.formattedValue,
    required this.sourceType,
    required this.sourceName,
    required this.isAbnormal,
    this.numericValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rangeLabel,
    this.interpretation,
    this.wasConverted = false,
    this.reportedDisplay,
  });

  final String observationId;
  final DateTime date;
  final double? numericValue;
  final String formattedValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rangeLabel;
  final ObservationInterpretation? interpretation;
  final bool isAbnormal;
  final RecordSourceType sourceType;
  final String sourceName;
  final bool wasConverted;
  final String? reportedDisplay;

  String get formattedWithUnit =>
      (unit != null && unit!.isNotEmpty) && numericValue != null
      ? '$formattedValue $unit'
      : formattedValue;

  @override
  List<Object?> get props => [
    observationId,
    date,
    numericValue,
    formattedValue,
    unit,
    refLow,
    refHigh,
    rangeLabel,
    interpretation,
    isAbnormal,
    sourceType,
    sourceName,
    wasConverted,
    reportedDisplay,
  ];
}

class PdfReportMetricStats extends Equatable {
  const PdfReportMetricStats({
    required this.readingCount,
    required this.abnormalCount,
    this.min,
    this.max,
    this.average,
    this.latest,
    this.deltaFromPrevious,
    this.formattedMin,
    this.formattedMax,
    this.formattedAverage,
    this.formattedLatest,
    this.formattedDelta,
  });

  final int readingCount;
  final int abnormalCount;
  final double? min;
  final double? max;
  final double? average;
  final double? latest;
  final double? deltaFromPrevious;
  final String? formattedMin;
  final String? formattedMax;
  final String? formattedAverage;
  final String? formattedLatest;
  final String? formattedDelta;

  @override
  List<Object?> get props => [
    readingCount,
    abnormalCount,
    min,
    max,
    average,
    latest,
    deltaFromPrevious,
    formattedMin,
    formattedMax,
    formattedAverage,
    formattedLatest,
    formattedDelta,
  ];
}

class PdfReportMetricSection extends Equatable {
  const PdfReportMetricSection({
    required this.canonicalCode,
    required this.displayName,
    required this.panelName,
    required this.unit,
    required this.isQualitativeOnly,
    required this.hasMixedUnitSources,
    required this.points,
    required this.latestPoint,
    required this.stats,
  });

  final String canonicalCode;
  final String displayName;
  final String panelName;
  final String unit;
  final bool isQualitativeOnly;
  final bool hasMixedUnitSources;
  final List<PdfReportPoint> points;
  final PdfReportPoint latestPoint;
  final PdfReportMetricStats stats;

  @override
  List<Object?> get props => [
    canonicalCode,
    displayName,
    panelName,
    unit,
    isQualitativeOnly,
    hasMixedUnitSources,
    points,
    latestPoint,
    stats,
  ];
}

class PdfReportPanelGroup extends Equatable {
  const PdfReportPanelGroup({required this.panelName, required this.metrics});

  final String panelName;
  final List<PdfReportMetricSection> metrics;

  @override
  List<Object?> get props => [panelName, metrics];
}

class UnifiedReportData extends Equatable {
  const UnifiedReportData({
    required this.profileId,
    required this.profileName,
    required this.mode,
    required this.generatedAt,
    required this.dateRangeLabel,
    required this.unitSystemLabel,
    required this.panels,
    required this.sources,
    required this.totalMetricCount,
    required this.flaggedMetricCount,
    required this.totalReadingCount,
    this.totalFlaggedReadingCount = 0,
    this.profileBirthDate,
    this.profileGender,
    this.rangeStart,
    this.rangeEnd,
  });

  final String profileId;
  final String profileName;
  final String? profileBirthDate;
  final String? profileGender;
  final PdfReportMode mode;
  final DateTime generatedAt;
  final DateTime? rangeStart;
  final DateTime? rangeEnd;
  final String dateRangeLabel;
  final String unitSystemLabel;
  final List<PdfReportPanelGroup> panels;
  final List<PdfReportSourceSummary> sources;
  final int totalMetricCount;
  final int flaggedMetricCount;
  final int totalReadingCount;
  final int totalFlaggedReadingCount;

  bool get isEmpty => panels.isEmpty;

  @override
  List<Object?> get props => [
    profileId,
    profileName,
    profileBirthDate,
    profileGender,
    mode,
    generatedAt,
    rangeStart,
    rangeEnd,
    dateRangeLabel,
    unitSystemLabel,
    panels,
    sources,
    totalMetricCount,
    flaggedMetricCount,
    totalReadingCount,
    totalFlaggedReadingCount,
  ];
}

class GeneratedPdfReport extends Equatable {
  const GeneratedPdfReport({
    required this.bytes,
    required this.fileName,
    required this.pageCount,
    required this.data,
  });

  final Uint8List bytes;
  final String fileName;
  final int pageCount;
  final UnifiedReportData data;

  @override
  List<Object?> get props => [bytes, fileName, pageCount, data];
}

class PdfReportMetricOption extends Equatable {
  const PdfReportMetricOption({
    required this.canonicalCode,
    required this.displayName,
    required this.panelName,
    required this.readingCount,
  });

  final String canonicalCode;
  final String displayName;
  final String panelName;
  final int readingCount;

  @override
  List<Object?> get props => [
    canonicalCode,
    displayName,
    panelName,
    readingCount,
  ];
}

class PdfReportAvailableFilters extends Equatable {
  const PdfReportAvailableFilters({
    required this.sourceTypes,
    required this.metrics,
  });

  final Set<RecordSourceType> sourceTypes;
  final List<PdfReportMetricOption> metrics;

  @override
  List<Object?> get props => [sourceTypes, metrics];
}
