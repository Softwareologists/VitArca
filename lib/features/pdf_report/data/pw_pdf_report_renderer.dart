import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_models.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_renderer.dart';

class PwPdfReportRenderer implements PdfReportRenderer {
  const PwPdfReportRenderer();

  static const PdfColor _primary = PdfColor.fromInt(0xFF1B4D89);
  static const PdfColor _primaryLight = PdfColor.fromInt(0xFFF0F4F9);
  static const PdfColor _text = PdfColor.fromInt(0xFF111827);
  static const PdfColor _muted = PdfColor.fromInt(0xFF4A5568);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5E1);
  static const PdfColor _borderStrong = PdfColor.fromInt(0xFF1F2937);
  static const PdfColor _surfaceAlt = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _normalFg = PdfColor.fromInt(0xFF145A38);
  static const PdfColor _normalBg = PdfColor.fromInt(0xFFEAF6F0);
  static const PdfColor _bandFill = PdfColor.fromInt(0xFFE6F3EC);
  static const PdfColor _alertFg = PdfColor.fromInt(0xFF991B1B);
  static const PdfColor _alertBg = PdfColor.fromInt(0xFFFEECEC);

  @override
  Future<Result<GeneratedPdfReport>> render(UnifiedReportData data) async {
    try {
      final doc = pw.Document(
        title: _safe('VitArca ${data.mode.label} - ${data.profileName}'),
        author: 'VitArca Personal Health Vault',
      );

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 30),
          header: (context) => _buildRunningHeader(context, data),
          footer: (context) => _buildFooter(context),
          build: (context) => [
            _buildCoverHeader(data),
            pw.SizedBox(height: 10),
            _buildExecutiveSummaryStrip(data),
            if (data.flaggedMetricCount > 0) ...[
              pw.SizedBox(height: 10),
              ..._buildOutOfRangeCallout(data),
            ],
            if (data.sources.isNotEmpty) ...[
              pw.SizedBox(height: 12),
              _buildSourcesSection(data.sources),
            ],
            pw.SizedBox(height: 14),
            if (data.isEmpty)
              _buildEmptyState(data)
            else if (data.mode == PdfReportMode.latestSnapshot)
              ..._buildLatestSnapshotSections(data.panels)
            else
              ..._buildTrendSummarySections(data.panels),
          ],
        ),
      );

      final bytes = await doc.save();
      final slug = data.profileName
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      final safeSlug = slug.isEmpty ? 'profile' : slug;
      final modeSlug = data.mode == PdfReportMode.latestSnapshot
          ? 'snapshot'
          : 'trends';
      final dateStr = _formatIsoDate(data.generatedAt);
      final fileName = 'vitarca-$safeSlug-$modeSlug-$dateStr.pdf';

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

  pw.Widget _buildRunningHeader(pw.Context context, UnifiedReportData data) {
    if (context.pageNumber == 1) {
      return pw.SizedBox.shrink();
    }
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 10),
      padding: const pw.EdgeInsets.only(bottom: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _safe('VITARCA | ${data.mode.label.toUpperCase()}'),
            style: const pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.Text(
            _safe('${data.profileName} | ${data.dateRangeLabel}'),
            style: const pw.TextStyle(fontSize: 8.5, color: _muted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter(pw.Context context) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(
              'Generated locally by VitArca. Verify clinical decisions against original source reports.',
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildCoverHeader(UnifiedReportData data) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(height: 3, color: _primary),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(14, 11, 14, 11),
          decoration: const pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border(
              left: pw.BorderSide(color: _border, width: 0.8),
              right: pw.BorderSide(color: _border, width: 0.8),
              bottom: pw.BorderSide(color: _borderStrong, width: 1.0),
            ),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'VITARCA HEALTH SUMMARY',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: _primary,
                        letterSpacing: 1.0,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      _safe(data.profileName),
                      style: const pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: _text,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      _safe(_patientMetaLine(data)),
                      style: const pw.TextStyle(fontSize: 9, color: _muted),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 14),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: pw.BoxDecoration(
                      color: _surfaceAlt,
                      borderRadius: pw.BorderRadius.circular(3),
                      border: pw.Border.all(color: _borderStrong, width: 0.9),
                    ),
                    child: pw.Text(
                      _safe(data.mode.label.toUpperCase()),
                      style: const pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: _text,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    _safe('Period: ${data.dateRangeLabel}'),
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _safe('Units: ${data.unitSystemLabel}'),
                    style: const pw.TextStyle(fontSize: 8.5, color: _muted),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _safe('Generated: ${_formatIsoDate(data.generatedAt)}'),
                    style: const pw.TextStyle(fontSize: 8, color: _muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildExecutiveSummaryStrip(UnifiedReportData data) {
    final hasFlagged = data.flaggedMetricCount > 0;
    return pw.Row(
      children: [
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Metrics',
            value: '${data.totalMetricCount}',
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Out of Range',
            value: '${data.flaggedMetricCount}',
            bgColor: hasFlagged ? _alertBg : _surfaceAlt,
            valueColor: hasFlagged ? _alertFg : _text,
            borderColor: hasFlagged ? _borderStrong : _border,
            borderWidth: hasFlagged ? 1.4 : 0.7,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Total Readings',
            value: '${data.totalReadingCount}',
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Data Sources',
            value: '${data.sources.length}',
          ),
        ),
      ],
    );
  }

  pw.Widget _summaryStatBox({
    required String label,
    required String value,
    PdfColor bgColor = _surfaceAlt,
    PdfColor valueColor = _text,
    PdfColor borderColor = _border,
    double borderWidth = 0.7,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: pw.BoxDecoration(
        color: bgColor,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: borderColor, width: borderWidth),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            _safe(label.toUpperCase()),
            style: const pw.TextStyle(
              fontSize: 7.2,
              fontWeight: pw.FontWeight.bold,
              color: _muted,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            _safe(value),
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  List<pw.Widget> _buildOutOfRangeCallout(UnifiedReportData data) {
    final flagged = [
      for (final panel in data.panels)
        for (final metric in panel.metrics)
          if (metric.latestPoint.isAbnormal) metric,
    ];
    if (flagged.isEmpty) {
      return const [];
    }

    pw.Widget buildRow(PdfReportMetricSection metric) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              _safe('[${_statusLabel(metric.latestPoint).toUpperCase()}] '),
              style: const pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: _alertFg,
              ),
            ),
            pw.Expanded(
              child: pw.RichText(
                text: pw.TextSpan(
                  style: const pw.TextStyle(fontSize: 8.5, color: _text),
                  children: [
                    pw.TextSpan(
                      text: _safe('${metric.displayName}: '),
                      style: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: _safe(
                        _humanizeUnits(metric.latestPoint.formattedWithUnit),
                      ),
                      style: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: _safe(
                        '  (Ref: ${_humanizeUnits(metric.latestPoint.rangeLabel ?? "-")} | '
                        '${_formatIsoDate(metric.latestPoint.date)} | '
                        '${metric.latestPoint.sourceName})',
                      ),
                      style: const pw.TextStyle(color: _muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final header = pw.Text(
      'OUT OF RANGE - ATTENTION (${flagged.length})',
      style: const pw.TextStyle(
        fontSize: 8.5,
        fontWeight: pw.FontWeight.bold,
        color: _alertFg,
        letterSpacing: 0.4,
      ),
    );

    if (flagged.length <= 10) {
      return [
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: pw.BoxDecoration(
            color: _alertBg,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(color: _borderStrong, width: 1.2),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              header,
              pw.SizedBox(height: 4),
              for (final metric in flagged) buildRow(metric),
            ],
          ),
        ),
      ];
    }

    return [
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(10, 7, 10, 5),
        decoration: const pw.BoxDecoration(
          color: _alertBg,
          border: pw.Border(
            top: pw.BorderSide(color: _borderStrong, width: 1.2),
            left: pw.BorderSide(color: _borderStrong, width: 1.2),
            right: pw.BorderSide(color: _borderStrong, width: 1.2),
          ),
        ),
        child: header,
      ),
      for (var i = 0; i < flagged.length; i++)
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 2, 10, 2),
          decoration: pw.BoxDecoration(
            color: _alertBg,
            border: pw.Border(
              left: const pw.BorderSide(color: _borderStrong, width: 1.2),
              right: const pw.BorderSide(color: _borderStrong, width: 1.2),
              bottom: i == flagged.length - 1
                  ? const pw.BorderSide(color: _borderStrong, width: 1.2)
                  : pw.BorderSide.none,
            ),
          ),
          child: buildRow(flagged[i]),
        ),
    ];
  }

  pw.Widget _buildSourcesSection(List<PdfReportSourceSummary> sources) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'DATA SOURCES & PROVENANCE',
          style: const pw.TextStyle(
            fontSize: 8.2,
            fontWeight: pw.FontWeight.bold,
            color: _text,
            letterSpacing: 0.5,
          ),
        ),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          border: pw.TableBorder.all(color: _border, width: 0.5),
          headerStyle: const pw.TextStyle(
            fontSize: 8,
            fontWeight: pw.FontWeight.bold,
            color: _text,
          ),
          headerDecoration: const pw.BoxDecoration(color: _primaryLight),
          cellStyle: const pw.TextStyle(fontSize: 8, color: _text),
          cellPadding: const pw.EdgeInsets.symmetric(
            horizontal: 7,
            vertical: 3.5,
          ),
          columnWidths: const {
            0: pw.FlexColumnWidth(2.2),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(0.9),
            3: pw.FlexColumnWidth(1.8),
          },
          headers: const ['Source', 'Type', 'Readings', 'Date Coverage'],
          data: [
            for (final src in sources)
              [
                _safe(src.sourceName),
                _safe(_sourceTypeLabel(src.sourceType)),
                '${src.readingCount}',
                _safe(_dateSpan(src.earliestDate, src.latestDate)),
              ],
          ],
        ),
      ],
    );
  }

  pw.Widget _buildEmptyState(UnifiedReportData data) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(18),
      decoration: pw.BoxDecoration(
        color: _surfaceAlt,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _border),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'No matching health observations found',
            style: const pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            _safe(
              'No observations matched the selected period (${data.dateRangeLabel}), sources, or metrics for ${data.profileName}.',
            ),
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ],
      ),
    );
  }

  List<pw.Widget> _buildLatestSnapshotSections(
    List<PdfReportPanelGroup> panels,
  ) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final panel = panels[i];
      if (i > 0) widgets.add(pw.SizedBox(height: 12));
      if (panel.metrics.length <= 6) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(panel.panelName, panel.metrics.length),
                  pw.SizedBox(height: 5),
                  _buildSnapshotTable(panel.metrics),
                ],
              ),
            ],
          ),
        );
      } else {
        widgets.add(_buildPanelBanner(panel.panelName, panel.metrics.length));
        widgets.add(pw.SizedBox(height: 5));
        widgets.add(_buildSnapshotTable(panel.metrics));
      }
    }
    return widgets;
  }

  pw.Widget _buildPanelBanner(String panelName, int metricCount) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: const pw.BoxDecoration(
        color: _primaryLight,
        border: pw.Border(left: pw.BorderSide(color: _borderStrong, width: 3)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _safe(panelName),
            style: const pw.TextStyle(
              fontSize: 10.5,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.Text(
            metricCount == 1 ? '1 metric' : '$metricCount metrics',
            style: const pw.TextStyle(fontSize: 8.5, color: _muted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSnapshotTable(List<PdfReportMetricSection> metrics) {
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.1),
        1: pw.FlexColumnWidth(1.55),
        2: pw.FlexColumnWidth(1.45),
        3: pw.FlexColumnWidth(1.0),
        4: pw.FlexColumnWidth(1.05),
        5: pw.FlexColumnWidth(1.55),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _surfaceAlt),
          children: [
            _tableHeaderCell('Metric'),
            _tableHeaderCell('Latest Value'),
            _tableHeaderCell('Reference'),
            _tableHeaderCell('Status'),
            _tableHeaderCell('Date'),
            _tableHeaderCell('Source'),
          ],
        ),
        for (var i = 0; i < metrics.length; i++)
          _buildSnapshotRow(metrics[i], shaded: i.isOdd),
      ],
    );
  }

  pw.TableRow _buildSnapshotRow(
    PdfReportMetricSection section, {
    required bool shaded,
  }) {
    final latest = section.latestPoint;
    final abnormal = latest.isAbnormal;
    final subLabel = latest.wasConverted && latest.reportedDisplay != null
        ? 'Orig: ${latest.reportedDisplay}'
        : null;

    return pw.TableRow(
      decoration: abnormal
          ? const pw.BoxDecoration(color: _alertBg)
          : (shaded
                ? const pw.BoxDecoration(color: _surfaceAlt)
                : const pw.BoxDecoration(color: PdfColors.white)),
      children: [
        _tableCell(section.displayName, bold: abnormal),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                _safe(_humanizeUnits(latest.formattedWithUnit)),
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: abnormal
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                  color: abnormal ? _alertFg : _text,
                ),
              ),
              if (subLabel != null)
                pw.Text(
                  _safe(_humanizeUnits(subLabel)),
                  style: const pw.TextStyle(fontSize: 7, color: _muted),
                ),
            ],
          ),
        ),
        _tableCell(_humanizeUnits(latest.rangeLabel ?? '-'), bold: abnormal),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4.5),
          child: _statusBadge(latest),
        ),
        _tableCell(_formatIsoDate(latest.date), bold: abnormal),
        _tableCell(latest.sourceName, bold: abnormal),
      ],
    );
  }

  List<pw.Widget> _buildTrendSummarySections(List<PdfReportPanelGroup> panels) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final panel = panels[i];
      if (i > 0) widgets.add(pw.SizedBox(height: 12));
      if (panel.metrics.isNotEmpty) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(panel.panelName, panel.metrics.length),
                  pw.SizedBox(height: 7),
                  _buildTrendMetricCard(panel.metrics.first),
                ],
              ),
            ],
          ),
        );
        widgets.add(pw.SizedBox(height: 9));
        for (var j = 1; j < panel.metrics.length; j++) {
          widgets.add(
            pw.Wrap(children: [_buildTrendMetricCard(panel.metrics[j])]),
          );
          widgets.add(pw.SizedBox(height: 9));
        }
      }
    }
    return widgets;
  }

  pw.Widget _buildTrendMetricCard(PdfReportMetricSection section) {
    final numericPoints = section.points
        .where((p) => p.numericValue != null)
        .toList();
    final recentPoints = section.points.length > 8
        ? section.points.sublist(section.points.length - 8)
        : section.points;
    final latestAbnormal = section.latestPoint.isAbnormal;

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(
          color: latestAbnormal ? _borderStrong : _border,
          width: latestAbnormal ? 1.4 : 0.7,
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.RichText(
                  text: pw.TextSpan(
                    children: [
                      pw.TextSpan(
                        text: _safe(section.displayName),
                        style: const pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _text,
                        ),
                      ),
                      if (section.unit.isNotEmpty)
                        pw.TextSpan(
                          text: _safe('  (${_humanizeUnits(section.unit)})'),
                          style: const pw.TextStyle(
                            fontSize: 8.5,
                            color: _muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (section.hasMixedUnitSources) ...[
                pw.Container(
                  margin: const pw.EdgeInsets.only(right: 6),
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    color: _surfaceAlt,
                    borderRadius: pw.BorderRadius.circular(3),
                    border: pw.Border.all(color: _border, width: 0.6),
                  ),
                  child: pw.Text(
                    _safe('Normalized to ${_humanizeUnits(section.unit)}'),
                    style: const pw.TextStyle(
                      fontSize: 7,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                ),
              ],
              _statusBadge(section.latestPoint),
            ],
          ),
          pw.SizedBox(height: 6),
          _buildTrendStatsRow(section),
          if (!section.isQualitativeOnly && numericPoints.length >= 2) ...[
            pw.SizedBox(height: 7),
            _buildVectorTrendChart(numericPoints),
          ] else if (section.isQualitativeOnly) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              'Qualitative metric (non-numeric results listed below).',
              style: const pw.TextStyle(fontSize: 8, color: _muted),
            ),
          ] else ...[
            pw.SizedBox(height: 6),
            pw.Text(
              'Single numeric reading in selected period (2+ readings required to plot a trend line).',
              style: const pw.TextStyle(fontSize: 8, color: _muted),
            ),
          ],
          pw.SizedBox(height: 7),
          if (section.points.length > 8)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                'Showing latest 8 of ${section.points.length} readings:',
                style: const pw.TextStyle(fontSize: 7.5, color: _muted),
              ),
            ),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.4),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.1),
              1: pw.FlexColumnWidth(1.5),
              2: pw.FlexColumnWidth(1.3),
              3: pw.FlexColumnWidth(0.95),
              4: pw.FlexColumnWidth(1.65),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _surfaceAlt),
                children: [
                  _tableHeaderCell('Date', fontSize: 7.5),
                  _tableHeaderCell('Value', fontSize: 7.5),
                  _tableHeaderCell('Reference', fontSize: 7.5),
                  _tableHeaderCell('Status', fontSize: 7.5),
                  _tableHeaderCell('Source', fontSize: 7.5),
                ],
              ),
              for (final point in recentPoints.reversed)
                pw.TableRow(
                  decoration: point.isAbnormal
                      ? const pw.BoxDecoration(color: _alertBg)
                      : null,
                  children: [
                    _tableCell(
                      _formatIsoDate(point.date),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                    ),
                    _tableCell(
                      _humanizeUnits(
                        point.wasConverted && point.reportedDisplay != null
                            ? '${point.formattedWithUnit} (orig ${point.reportedDisplay})'
                            : point.formattedWithUnit,
                      ),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                    ),
                    _tableCell(
                      _humanizeUnits(point.rangeLabel ?? '-'),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      child: _statusBadge(point, fontSize: 6.8),
                    ),
                    _tableCell(
                      point.sourceName,
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildTrendStatsRow(PdfReportMetricSection section) {
    final s = section.stats;
    final unitSuffix = section.unit.isNotEmpty
        ? ' ${_humanizeUnits(section.unit)}'
        : '';
    final latestText =
        section.latestPoint.numericValue != null && s.formattedLatest != null
        ? '${s.formattedLatest}$unitSuffix'
        : _humanizeUnits(section.latestPoint.formattedWithUnit);
    final items = <({String label, String value})>[
      (label: 'Latest', value: latestText),
      (label: 'Min', value: s.formattedMin ?? '-'),
      (label: 'Max', value: s.formattedMax ?? '-'),
      (label: 'Avg', value: s.formattedAverage ?? '-'),
      (label: 'Delta', value: s.formattedDelta ?? '-'),
      (label: 'Readings', value: '${s.readingCount}'),
    ];
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(
        color: _surfaceAlt,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Row(
        children: [
          for (var i = 0; i < items.length; i++)
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    _safe(items[i].label.toUpperCase()),
                    style: const pw.TextStyle(fontSize: 6.8, color: _muted),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    _safe(items[i].value),
                    style: pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: i == 0 && section.latestPoint.isAbnormal
                          ? _alertFg
                          : _text,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  pw.Widget _buildVectorTrendChart(List<PdfReportPoint> points) {
    final values = <double>[
      for (final p in points) p.numericValue!,
      for (final p in points)
        if (p.refLow != null) p.refLow!,
      for (final p in points)
        if (p.refHigh != null) p.refHigh!,
    ];
    var rawMin = values.reduce(math.min);
    var rawMax = values.reduce(math.max);
    final rawSpan = rawMax - rawMin;
    final padY = rawSpan > 0
        ? rawSpan * 0.14
        : math.max(rawMax.abs() * 0.15, 1.0);
    rawMin -= padY;
    rawMax += padY;
    if (values.every((v) => v >= 0) && rawMin < 0) {
      rawMin = 0;
    }
    final bounds = _niceAxisBounds(rawMin, rawMax);
    final minY = bounds.minY;
    final maxY = bounds.maxY;
    final safeSpanY = math.max(maxY - minY, 1e-6);
    final midY = (minY + maxY) / 2.0;

    final minX = points.first.date.millisecondsSinceEpoch.toDouble();
    final maxX = points.last.date.millisecondsSinceEpoch.toDouble();
    final hasTimeSpan = maxX > minX;
    final spanX = hasTimeSpan ? (maxX - minX) : 1.0;

    String fmtAxis(double v) {
      if ((v - v.roundToDouble()).abs() < 0.001) {
        return v.round().toString();
      }
      return v.toStringAsFixed(1);
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(
          height: 88,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Container(
                width: 42,
                padding: const pw.EdgeInsets.only(right: 5, top: 4, bottom: 4),
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      fmtAxis(maxY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                    pw.Text(
                      fmtAxis(midY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                    pw.Text(
                      fmtAxis(minY),
                      style: const pw.TextStyle(fontSize: 7, color: _muted),
                    ),
                  ],
                ),
              ),
              pw.Expanded(
                child: pw.CustomPaint(
                  size: const PdfPoint(432, 88),
                  painter: (canvas, size) {
                    // PdfGraphics has origin (0, 0) at bottom-left.
                    canvas
                      ..setFillColor(_surfaceAlt)
                      ..drawRect(0, 0, size.x, size.y)
                      ..fillPath();

                    double mapX(int index) {
                      final ratio = hasTimeSpan
                          ? (points[index].date.millisecondsSinceEpoch
                                        .toDouble() -
                                    minX) /
                                spanX
                          : index / math.max(points.length - 1, 1);
                      return 10 + ratio * (size.x - 20);
                    }

                    double mapY(double v) {
                      final ratio = (v - minY) / safeSpanY;
                      return 7 + ratio * (size.y - 14);
                    }

                    PdfReportPoint? refPoint;
                    for (var i = points.length - 1; i >= 0; i--) {
                      if (points[i].refLow != null ||
                          points[i].refHigh != null) {
                        refPoint = points[i];
                        break;
                      }
                    }
                    final bandLow = refPoint?.refLow;
                    final bandHigh = refPoint?.refHigh;
                    if (bandLow != null || bandHigh != null) {
                      final y0 = (bandLow != null ? mapY(bandLow) : 0.0).clamp(
                        0.0,
                        size.y,
                      );
                      final y1 = (bandHigh != null ? mapY(bandHigh) : size.y)
                          .clamp(0.0, size.y);
                      if (y1 > y0) {
                        canvas
                          ..setFillColor(_bandFill)
                          ..drawRect(0, y0, size.x, y1 - y0)
                          ..fillPath();
                      }
                      if (bandLow != null) {
                        _drawDashedHorizontalLine(canvas, size.x, y0);
                      }
                      if (bandHigh != null) {
                        _drawDashedHorizontalLine(canvas, size.x, y1);
                      }
                    }

                    canvas
                      ..setStrokeColor(_border)
                      ..setLineWidth(0.4)
                      ..moveTo(0, size.y / 2)
                      ..lineTo(size.x, size.y / 2)
                      ..strokePath();

                    canvas
                      ..setStrokeColor(_border)
                      ..setLineWidth(0.7)
                      ..drawRect(0, 0, size.x, size.y)
                      ..strokePath();

                    canvas
                      ..setStrokeColor(_primary)
                      ..setLineWidth(1.6)
                      ..moveTo(mapX(0), mapY(points.first.numericValue!));
                    for (var i = 1; i < points.length; i++) {
                      canvas.lineTo(mapX(i), mapY(points[i].numericValue!));
                    }
                    canvas.strokePath();

                    for (var i = 0; i < points.length; i++) {
                      final pt = points[i];
                      final px = mapX(i);
                      final py = mapY(pt.numericValue!);
                      if (pt.isAbnormal) {
                        const r = 4.2;
                        canvas
                          ..setFillColor(_alertFg)
                          ..moveTo(px, py + r)
                          ..lineTo(px + r, py)
                          ..lineTo(px, py - r)
                          ..lineTo(px - r, py)
                          ..closePath()
                          ..fillPath();
                      } else {
                        canvas
                          ..setFillColor(_primary)
                          ..drawEllipse(px, py, 2.7, 2.7)
                          ..fillPath();
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 42),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                _formatIsoDate(points.first.date),
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
              pw.Text(
                'Dashed lines: normal range | Circle: normal | Diamond: out of range',
                style: const pw.TextStyle(fontSize: 6.5, color: _muted),
              ),
              pw.Text(
                _formatIsoDate(points.last.date),
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static void _drawDashedHorizontalLine(
    PdfGraphics canvas,
    double width,
    double y,
  ) {
    canvas
      ..setStrokeColor(_muted)
      ..setLineWidth(0.7);
    for (double x = 0; x < width; x += 6) {
      canvas
        ..moveTo(x, y)
        ..lineTo(math.min(x + 3.5, width), y)
        ..strokePath();
    }
  }

  static ({double minY, double maxY}) _niceAxisBounds(
    double rawMin,
    double rawMax,
  ) {
    final span = math.max(rawMax - rawMin, 1e-6);
    final roughStep = span / 3.5;
    final mag = math
        .pow(10, (math.log(roughStep) / math.ln10).floor())
        .toDouble();
    const candidates = [1.0, 2.0, 2.5, 5.0, 10.0];
    var step = candidates.last * mag;
    for (final m in candidates) {
      final s = m * mag;
      if (s >= roughStep) {
        step = s;
        break;
      }
    }
    return (
      minY: (rawMin / step).floorToDouble() * step,
      maxY: (rawMax / step).ceilToDouble() * step,
    );
  }

  pw.Widget _tableHeaderCell(String text, {double fontSize = 8}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
      child: pw.Text(
        _safe(text),
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: pw.FontWeight.bold,
          color: _text,
        ),
      ),
    );
  }

  pw.Widget _tableCell(String text, {double fontSize = 8, bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
      child: pw.Text(
        _safe(text),
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: _text,
        ),
      ),
    );
  }

  pw.Widget _statusBadge(PdfReportPoint point, {double fontSize = 7.2}) {
    final label = _statusLabel(point);
    final abnormal = point.isAbnormal;
    final bg = abnormal
        ? _alertBg
        : (label == 'Normal' ? _normalBg : _surfaceAlt);
    final fg = abnormal ? _alertFg : (label == 'Normal' ? _normalFg : _muted);
    final borderColor = abnormal ? _borderStrong : _border;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(3),
        border: pw.Border.all(color: borderColor, width: abnormal ? 1.1 : 0.5),
      ),
      child: pw.Text(
        _safe(abnormal ? label.toUpperCase() : label),
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: abnormal ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: fg,
        ),
      ),
    );
  }

  static String _statusLabel(PdfReportPoint point) {
    switch (point.interpretation) {
      case ObservationInterpretation.criticalHigh:
        return 'Crit High';
      case ObservationInterpretation.criticalLow:
        return 'Crit Low';
      case ObservationInterpretation.high:
        return 'High';
      case ObservationInterpretation.low:
        return 'Low';
      case ObservationInterpretation.abnormal:
        return 'Abnormal';
      case ObservationInterpretation.normal:
        return 'Normal';
      case ObservationInterpretation.unknown:
      case null:
        if (point.isAbnormal) {
          if (point.numericValue != null &&
              point.refHigh != null &&
              point.numericValue! > point.refHigh!) {
            return 'High';
          }
          if (point.numericValue != null &&
              point.refLow != null &&
              point.numericValue! < point.refLow!) {
            return 'Low';
          }
          return 'Flagged';
        }
        if (point.refLow != null || point.refHigh != null) {
          return 'Normal';
        }
        return 'Recorded';
    }
  }

  static String _patientMetaLine(UnifiedReportData data) {
    final parts = <String>[];
    if (data.profileBirthDate != null && data.profileBirthDate!.isNotEmpty) {
      parts.add('DOB: ${data.profileBirthDate}');
    }
    if (data.profileGender != null && data.profileGender!.isNotEmpty) {
      parts.add(data.profileGender!);
    }
    if (parts.isEmpty) {
      return 'Personal Health Record Export';
    }
    return parts.join(' | ');
  }

  static String _sourceTypeLabel(RecordSourceType type) {
    return switch (type) {
      RecordSourceType.labPdf => 'Lab Report (PDF)',
      RecordSourceType.vendorDevice => 'Medical Device',
      RecordSourceType.healthConnect => 'Health Connect',
      RecordSourceType.healthKit => 'Apple Health',
      RecordSourceType.fhirImport => 'FHIR Import',
      RecordSourceType.manual => 'Manual Entry',
    };
  }

  static String _dateSpan(DateTime start, DateTime end) {
    final s = _formatIsoDate(start);
    final e = _formatIsoDate(end);
    return s == e ? s : '$s to $e';
  }

  static String _formatIsoDate(DateTime dt) {
    final utc = dt.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${utc.year}-${two(utc.month)}-${two(utc.day)}';
  }

  static String _humanizeUnits(String raw) {
    return raw
        .replaceAll('mm[Hg]', 'mmHg')
        .replaceAllMapped(
          RegExp(r'(^|[\s(])/min(?=$|[\s)])'),
          (m) => '${m[1]}bpm',
        );
  }

  // Standard PDF Type1 Helvetica supports WinAnsi/Latin-1 only; normalize common Unicode symbols.
  static String _safe(String raw) {
    return raw
        .replaceAll('\r\n', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('\t', ' ')
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u2264', '<=')
        .replaceAll('\u2265', '>=')
        .replaceAll('\u2014', '-')
        .replaceAll('\u2013', '-')
        .replaceAll('\u00B7', '|')
        .replaceAll('\u2022', '*')
        .replaceAll('\u00B5', 'u')
        .replaceAll('\u03BC', 'u')
        .replaceAll('\u2192', '->')
        .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF]'), '?');
  }
}
