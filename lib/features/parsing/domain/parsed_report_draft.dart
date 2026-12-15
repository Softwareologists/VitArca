import 'package:equatable/equatable.dart';

enum ExtractionStrategy {
  learnedTemplate('learned_template'),
  localLlm('local_llm'),
  byokLlm('byok_llm'),
  heuristic('heuristic');

  const ExtractionStrategy(this.wireValue);

  final String wireValue;
}

class ExtractedObservationDraft extends Equatable {
  const ExtractedObservationDraft({
    required this.id,
    required this.rawLabel,
    required this.confidence,
    required this.sourcePage,
    this.canonicalCode,
    this.canonicalName,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
    this.sourceSnippet,
    this.needsReview = false,
    this.reviewReasons = const [],
  });

  final String id;
  final String rawLabel;
  final String? canonicalCode;
  final String? canonicalName;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;
  final double confidence;
  final int sourcePage;
  final String? sourceSnippet;
  final bool needsReview;
  final List<String> reviewReasons;

  bool get hasValue =>
      numericValue != null ||
      (textValue != null && textValue!.trim().isNotEmpty);

  ExtractedObservationDraft copyWith({
    String? rawLabel,
    String? canonicalCode,
    String? canonicalName,
    double? numericValue,
    bool clearNumericValue = false,
    String? textValue,
    bool clearTextValue = false,
    String? unit,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
    double? confidence,
    int? sourcePage,
    String? sourceSnippet,
    bool? needsReview,
    List<String>? reviewReasons,
  }) {
    return ExtractedObservationDraft(
      id: id,
      rawLabel: rawLabel ?? this.rawLabel,
      canonicalCode: canonicalCode ?? this.canonicalCode,
      canonicalName: canonicalName ?? this.canonicalName,
      numericValue: clearNumericValue
          ? null
          : (numericValue ?? this.numericValue),
      textValue: clearTextValue ? null : (textValue ?? this.textValue),
      unit: unit ?? this.unit,
      refLow: refLow ?? this.refLow,
      refHigh: refHigh ?? this.refHigh,
      rawReferenceText: rawReferenceText ?? this.rawReferenceText,
      confidence: confidence ?? this.confidence,
      sourcePage: sourcePage ?? this.sourcePage,
      sourceSnippet: sourceSnippet ?? this.sourceSnippet,
      needsReview: needsReview ?? this.needsReview,
      reviewReasons: reviewReasons ?? this.reviewReasons,
    );
  }

  @override
  List<Object?> get props => [
    id,
    rawLabel,
    canonicalCode,
    canonicalName,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
    rawReferenceText,
    confidence,
    sourcePage,
    sourceSnippet,
    needsReview,
    reviewReasons,
  ];
}

class ParsedReportDraft extends Equatable {
  const ParsedReportDraft({
    required this.reportTitle,
    required this.vendorName,
    required this.observations,
    required this.strategyUsed,
    required this.overallConfidence,
    this.reportDate,
    this.warnings = const [],
  });

  final String reportTitle;
  final String vendorName;
  final DateTime? reportDate;
  final List<ExtractedObservationDraft> observations;
  final ExtractionStrategy strategyUsed;
  final double overallConfidence;
  final List<String> warnings;

  ParsedReportDraft copyWith({
    String? reportTitle,
    String? vendorName,
    DateTime? reportDate,
    List<ExtractedObservationDraft>? observations,
    ExtractionStrategy? strategyUsed,
    double? overallConfidence,
    List<String>? warnings,
  }) {
    return ParsedReportDraft(
      reportTitle: reportTitle ?? this.reportTitle,
      vendorName: vendorName ?? this.vendorName,
      reportDate: reportDate ?? this.reportDate,
      observations: observations ?? this.observations,
      strategyUsed: strategyUsed ?? this.strategyUsed,
      overallConfidence: overallConfidence ?? this.overallConfidence,
      warnings: warnings ?? this.warnings,
    );
  }

  @override
  List<Object?> get props => [
    reportTitle,
    vendorName,
    reportDate,
    observations,
    strategyUsed,
    overallConfidence,
    warnings,
  ];
}
