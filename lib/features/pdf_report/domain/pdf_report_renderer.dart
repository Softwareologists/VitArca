import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_models.dart';

abstract class PdfReportRenderer {
  Future<Result<GeneratedPdfReport>> render(UnifiedReportData data);
}
