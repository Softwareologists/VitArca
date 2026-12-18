import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/pdf/pdf_styles.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_renderer.dart';

part 'pw_pdf_sections.dart';
part 'pw_pdf_trend_chart.dart';
part 'pw_pdf_styles.dart';

class PwPdfReportRenderer implements PdfReportRenderer {
  const PwPdfReportRenderer();

  @override
  Future<Result<GeneratedPdfReport>> render(UnifiedReportData data) async {
    try {
      final doc = pw.Document(
        title: _safe('${Brand.name} ${data.mode.label} - ${data.profileName}'),
        author: Brand.name,
      );

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(30, 22, 30, 24),
          header: (context) => _buildRunningHeader(context, data),
          footer: (context) => _buildFooter(context),
          build: (context) => [
            _buildCoverHeader(data),
            pw.SizedBox(height: 8),
            _buildExecutiveSummaryStrip(data),
            if (data.flaggedMetricCount > 0) ...[
              pw.SizedBox(height: 8),
              ..._buildOutOfRangeCallout(data),
            ],
            pw.SizedBox(height: 10),
            if (data.isEmpty)
              _buildEmptyState(data)
            else if (data.mode == PdfReportMode.latestSnapshot)
              ..._buildLatestSnapshotSections(data.panels)
            else
              ..._buildTrendSummarySections(data.panels),
            if (data.sources.isNotEmpty) ...[
              pw.SizedBox(height: 12),
              _buildSourcesSection(data.sources),
            ],
          ],
        ),
      );

      final bytes = await doc.save();
      final safeSlug = sanitizeFileName(
        data.profileName,
        fallback: 'profile',
        separator: '-',
      );
      final modeSlug = data.mode == PdfReportMode.latestSnapshot
          ? 'snapshot'
          : 'trends';
      final dateStr = formatIsoDate(data.generatedAt, utc: true);
      final fileName = '${Brand.fileSlug}-$safeSlug-$modeSlug-$dateStr.pdf';

      return Success(
        GeneratedPdfReport(
          bytes: Uint8List.fromList(bytes),
          fileName: fileName,
          pageCount: doc.document.pdfPageList.pages.length,
          data: data,
        ),
      );
    } catch (error) {
      return Failure(
        ParsingFailure('Failed to generate PDF report: $error', cause: error),
      );
    }
  }
}
