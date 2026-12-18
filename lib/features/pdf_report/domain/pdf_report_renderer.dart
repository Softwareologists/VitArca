import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';

abstract class PdfReportRenderer {
  Future<Result<GeneratedPdfReport>> render(UnifiedReportData data);
}
