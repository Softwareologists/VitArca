import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_models.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_renderer.dart';
import 'package:vitarca/features/pdf_report/domain/unified_report_aggregator.dart';

class PdfReportService {
  const PdfReportService({required this.aggregator, required this.renderer});

  final UnifiedReportAggregator aggregator;
  final PdfReportRenderer renderer;

  Future<Result<PdfReportAvailableFilters>> loadAvailableFilters(
    String profileId,
  ) {
    return aggregator.loadAvailableFilters(profileId);
  }

  Future<Result<GeneratedPdfReport>> generateReport({
    required PdfReportFilter filter,
    required UnitPreferences preferences,
  }) async {
    final dataResult = await aggregator.aggregate(
      filter: filter,
      preferences: preferences,
    );
    if (dataResult is Failure<UnifiedReportData>) {
      return Failure(dataResult.error);
    }
    final data = (dataResult as Success<UnifiedReportData>).value;
    return renderer.render(data);
  }
}
