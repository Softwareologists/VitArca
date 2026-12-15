import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/storage/attachment_store.dart';

enum RecordsDateRange {
  any('Any date'),
  last30Days('Last 30 days'),
  last6Months('Last 6 months'),
  lastYear('Last 12 months'),
  custom('Custom range');

  const RecordsDateRange(this.label);

  final String label;
}

class RecordsSearchFilter extends Equatable {
  const RecordsSearchFilter({
    this.query = '',
    this.sourceType,
    this.flaggedOnly = false,
    this.dateRange = RecordsDateRange.any,
    this.customStartDate,
    this.customEndDate,
  });

  final String query;
  final RecordSourceType? sourceType;
  final bool flaggedOnly;
  final RecordsDateRange dateRange;
  final DateTime? customStartDate;
  final DateTime? customEndDate;

  bool get hasActiveFilters =>
      query.trim().isNotEmpty ||
      sourceType != null ||
      flaggedOnly ||
      dateRange != RecordsDateRange.any;

  int get activeFilterCount {
    var count = 0;
    if (query.trim().isNotEmpty) count += 1;
    if (sourceType != null) count += 1;
    if (flaggedOnly) count += 1;
    if (dateRange != RecordsDateRange.any) count += 1;
    return count;
  }

  RecordsSearchFilter copyWith({
    String? query,
    RecordSourceType? sourceType,
    bool clearSourceType = false,
    bool? flaggedOnly,
    RecordsDateRange? dateRange,
    DateTime? customStartDate,
    DateTime? customEndDate,
    bool clearCustomDates = false,
  }) {
    return RecordsSearchFilter(
      query: query ?? this.query,
      sourceType: clearSourceType ? null : (sourceType ?? this.sourceType),
      flaggedOnly: flaggedOnly ?? this.flaggedOnly,
      dateRange: dateRange ?? this.dateRange,
      customStartDate: clearCustomDates
          ? null
          : (customStartDate ?? this.customStartDate),
      customEndDate: clearCustomDates
          ? null
          : (customEndDate ?? this.customEndDate),
    );
  }

  @override
  List<Object?> get props => [
    query,
    sourceType,
    flaggedOnly,
    dateRange,
    customStartDate,
    customEndDate,
  ];
}

class RecordTimelineEntry extends Equatable {
  const RecordTimelineEntry({
    required this.report,
    required this.observations,
    required this.normalCount,
    required this.abnormalCount,
    this.matchedObservations = const [],
  });

  final FhirDiagnosticReport report;
  final List<IndexedObservation> observations;
  final int normalCount;
  final int abnormalCount;
  final List<IndexedObservation> matchedObservations;

  bool get hasRetainedPdf =>
      report.attachmentSha256 != null && report.attachmentSha256!.isNotEmpty;

  bool get isDiscardedLabPdf =>
      report.provenance.sourceType == RecordSourceType.labPdf &&
      !hasRetainedPdf;

  RecordTimelineEntry withMatchedObservations(
    List<IndexedObservation> matched,
  ) {
    return RecordTimelineEntry(
      report: report,
      observations: observations,
      normalCount: normalCount,
      abnormalCount: abnormalCount,
      matchedObservations: matched,
    );
  }

  @override
  List<Object?> get props => [
    report,
    observations,
    normalCount,
    abnormalCount,
    matchedObservations,
  ];
}

class RecordMonthGroup extends Equatable {
  const RecordMonthGroup({
    required this.year,
    required this.month,
    required this.label,
    required this.entries,
  });

  final int year;
  final int month;
  final String label;
  final List<RecordTimelineEntry> entries;

  @override
  List<Object?> get props => [year, month, label, entries];
}

class ReportObservationPanel extends Equatable {
  const ReportObservationPanel({
    required this.panelName,
    required this.observations,
    required this.normalCount,
    required this.abnormalCount,
  });

  final String panelName;
  final List<IndexedObservation> observations;
  final int normalCount;
  final int abnormalCount;

  @override
  List<Object?> get props => [
    panelName,
    observations,
    normalCount,
    abnormalCount,
  ];
}

enum ReportDetailFilter { all, outOfRange, normal }

class ReportDetailData extends Equatable {
  const ReportDetailData({
    required this.report,
    required this.observations,
    required this.panels,
    required this.normalCount,
    required this.abnormalCount,
    this.attachmentMeta,
  });

  final FhirDiagnosticReport report;
  final List<IndexedObservation> observations;
  final List<ReportObservationPanel> panels;
  final int normalCount;
  final int abnormalCount;
  final StoredAttachmentMeta? attachmentMeta;

  bool get hasRetainedPdf =>
      report.attachmentSha256 != null && report.attachmentSha256!.isNotEmpty;

  bool get isDiscardedLabPdf =>
      report.provenance.sourceType == RecordSourceType.labPdf &&
      !hasRetainedPdf;

  @override
  List<Object?> get props => [
    report,
    observations,
    panels,
    normalCount,
    abnormalCount,
    attachmentMeta,
  ];
}

class RetainedPdfDocument extends Equatable {
  const RetainedPdfDocument({
    required this.fileName,
    required this.sizeBytes,
    required this.pageCount,
    required this.pdfBytes,
  });

  final String fileName;
  final int sizeBytes;
  final int pageCount;
  final Uint8List pdfBytes;

  @override
  List<Object?> get props => [fileName, sizeBytes, pageCount, pdfBytes];
}

bool isAbnormalInterpretation(ObservationInterpretation? interpretation) {
  return switch (interpretation) {
    ObservationInterpretation.high ||
    ObservationInterpretation.low ||
    ObservationInterpretation.criticalHigh ||
    ObservationInterpretation.criticalLow ||
    ObservationInterpretation.abnormal => true,
    ObservationInterpretation.normal ||
    ObservationInterpretation.unknown ||
    null => false,
  };
}

String recordSourceTypeLabel(RecordSourceType type) {
  return switch (type) {
    RecordSourceType.labPdf => 'Lab PDF',
    RecordSourceType.vendorDevice => 'Device',
    RecordSourceType.healthConnect => 'Health Connect',
    RecordSourceType.healthKit => 'Apple Health',
    RecordSourceType.fhirImport => 'FHIR Import',
    RecordSourceType.manual => 'Manual',
  };
}

String formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024.0;
  if (kb < 1024) return '${kb.round()} KB';
  final mb = kb / 1024.0;
  return '${mb.toStringAsFixed(1)} MB';
}

String formatClinicalNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

String formatIndexedObservationValue(IndexedObservation item) {
  final quantity = item.observation.valueQuantity;
  if (quantity != null) {
    final unit = quantity.unit.trim();
    final numStr = formatClinicalNumber(quantity.value);
    return unit.isEmpty ? numStr : '$numStr $unit';
  }
  if (item.normalizedValue != null) {
    final unit = (item.normalizedUnit ?? '').trim();
    final numStr = formatClinicalNumber(item.normalizedValue!);
    return unit.isEmpty ? numStr : '$numStr $unit';
  }
  final text = item.observation.valueString?.trim();
  if (text != null && text.isNotEmpty) return text;
  return '—';
}
