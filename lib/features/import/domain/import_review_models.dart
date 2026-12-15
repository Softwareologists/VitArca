import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';

bool observationNeedsAttention(ExtractedObservationDraft obs) {
  return obs.needsReview || obs.confidence < 0.75 || !obs.hasValue;
}

class PreparedPdfImport {
  const PreparedPdfImport({
    required this.fileName,
    required this.pdfBytes,
    required this.document,
    required this.initialDraft,
    required this.defaultRetainPdf,
  });

  final String fileName;
  final Uint8List pdfBytes;
  final IngestedPdfDocument document;
  final ParsedReportDraft initialDraft;
  final bool defaultRetainPdf;
}

class CommittedReportImport extends Equatable {
  const CommittedReportImport({
    required this.report,
    required this.observationCount,
    required this.retainedPdf,
    required this.templateLearned,
    this.learnedVendorName,
    this.templateLearningWarning,
  });

  final FhirDiagnosticReport report;
  final int observationCount;
  final bool retainedPdf;
  final bool templateLearned;
  final String? learnedVendorName;
  final String? templateLearningWarning;

  @override
  List<Object?> get props => [
    report,
    observationCount,
    retainedPdf,
    templateLearned,
    learnedVendorName,
    templateLearningWarning,
  ];
}

class ObservationEditInput extends Equatable {
  const ObservationEditInput({
    required this.rawLabel,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
    this.rawReferenceText,
    this.sourcePage = 1,
  });

  final String rawLabel;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final String? rawReferenceText;
  final int sourcePage;

  @override
  List<Object?> get props => [
    rawLabel,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
    rawReferenceText,
    sourcePage,
  ];
}
