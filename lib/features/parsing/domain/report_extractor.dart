import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';

abstract class ReportExtractor {
  String get extractorId;

  ExtractionStrategy get strategy;

  bool get isAvailable;

  Future<Result<ParsedReportDraft>> extract(IngestedPdfDocument document);
}
