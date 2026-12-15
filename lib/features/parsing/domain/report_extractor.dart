import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

abstract class ReportExtractor {
  String get extractorId;

  ExtractionStrategy get strategy;

  bool get isAvailable;

  Future<Result<ParsedReportDraft>> extract(IngestedPdfDocument document);
}

class PartialExtractionResult {
  const PartialExtractionResult({
    this.matchedDraft,
    this.remainingPageNumbers = const [],
    this.warnings = const [],
  });

  final ParsedReportDraft? matchedDraft;
  final List<int> remainingPageNumbers;
  final List<String> warnings;
}

abstract class PartialPageExtractor implements ReportExtractor {
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document,
  );
}
