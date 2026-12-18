part of 'pw_pdf_report_renderer.dart';

extension _PwPdfReportSections on PwPdfReportRenderer {
  pw.Widget _buildRunningHeader(pw.Context context, UnifiedReportData data) {
    if (context.pageNumber == 1) {
      return pw.SizedBox.shrink();
    }
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.only(bottom: 4),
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

  pw.Widget _buildFooter(pw.Context context) => PdfStyle.footer(context);

  pw.Widget _buildCoverHeader(UnifiedReportData data) {
    final metaLine = _patientMetaLine(data);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(height: 3, color: _primary),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: const pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border(
              left: pw.BorderSide(color: _border, width: 0.8),
              right: pw.BorderSide(color: _border, width: 0.8),
              bottom: pw.BorderSide(color: _border, width: 0.9),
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
                        fontSize: 7.8,
                        fontWeight: pw.FontWeight.bold,
                        color: _primary,
                        letterSpacing: 1.0,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      _safe(data.profileName),
                      style: const pw.TextStyle(
                        fontSize: 17,
                        fontWeight: pw.FontWeight.bold,
                        color: _text,
                      ),
                    ),
                    if (metaLine != null) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(
                        _safe(metaLine),
                        style: const pw.TextStyle(fontSize: 8.8, color: _muted),
                      ),
                    ],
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
                      vertical: 2.5,
                    ),
                    decoration: pw.BoxDecoration(
                      color: _surfaceAlt,
                      borderRadius: pw.BorderRadius.circular(3),
                      border: pw.Border.all(color: _border, width: 0.7),
                    ),
                    child: pw.Text(
                      _safe(data.mode.label.toUpperCase()),
                      style: const pw.TextStyle(
                        fontSize: 7.8,
                        fontWeight: pw.FontWeight.bold,
                        color: _muted,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    _safe('Period: ${_humanizeDateRange(data.dateRangeLabel)}'),
                    style: const pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    _safe('Units: ${data.unitSystemLabel}'),
                    style: const pw.TextStyle(fontSize: 8, color: _muted),
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    _safe('Generated: ${_formatHumanDate(data.generatedAt)}'),
                    style: const pw.TextStyle(fontSize: 7.8, color: _muted),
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
    final isTrend = data.mode == PdfReportMode.trendSummary;
    final outOfRangeLabel = isTrend ? 'Out of Range (Latest)' : 'Out of Range';
    final outOfRangeSub =
        isTrend && data.totalFlaggedReadingCount > data.flaggedMetricCount
        ? '${data.totalFlaggedReadingCount} total readings in period'
        : null;

    final boxHeight = outOfRangeSub != null ? 50.0 : 44.0;

    return pw.Row(
      children: [
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Metrics',
            value: '${data.totalMetricCount}',
            height: boxHeight,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: outOfRangeLabel,
            value: '${data.flaggedMetricCount}',
            subLabel: outOfRangeSub,
            height: boxHeight,
            bgColor: hasFlagged ? _alertBg : _surfaceAlt,
            valueColor: hasFlagged ? _alertFg : _text,
            borderColor: hasFlagged ? _borderStrong : _border,
            borderWidth: hasFlagged ? 1.4 : 0.7,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: isTrend ? 'Readings in Period' : 'Latest Readings',
            value: '${data.totalReadingCount}',
            height: boxHeight,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: _summaryStatBox(
            label: 'Data Sources',
            value: '${data.sources.length}',
            height: boxHeight,
          ),
        ),
      ],
    );
  }

  pw.Widget _summaryStatBox({
    required String label,
    required String value,
    String? subLabel,
    double height = 44,
    PdfColor bgColor = _surfaceAlt,
    PdfColor valueColor = _text,
    PdfColor borderColor = _border,
    double borderWidth = 0.7,
  }) {
    return pw.Container(
      height: height,
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: pw.BoxDecoration(
        color: bgColor,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: borderColor, width: borderWidth),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            _safe(label.toUpperCase()),
            style: const pw.TextStyle(
              fontSize: 7.0,
              fontWeight: pw.FontWeight.bold,
              color: _muted,
            ),
          ),
          pw.SizedBox(height: 1.5),
          pw.Text(
            _safe(value),
            style: pw.TextStyle(
              fontSize: 13.5,
              fontWeight: pw.FontWeight.bold,
              color: valueColor,
            ),
          ),
          if (subLabel != null) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              _safe(subLabel),
              style: const pw.TextStyle(fontSize: 6.8, color: _muted),
            ),
          ],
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
        padding: const pw.EdgeInsets.only(bottom: 1.5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              _safe('[${_statusLabel(metric.latestPoint).toUpperCase()}] '),
              style: const pw.TextStyle(
                fontSize: 8.3,
                fontWeight: pw.FontWeight.bold,
                color: _alertFg,
              ),
            ),
            pw.Expanded(
              child: pw.RichText(
                text: pw.TextSpan(
                  style: const pw.TextStyle(fontSize: 8.3, color: _text),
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
                        '${_formatHumanDate(metric.latestPoint.date)} | '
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
      'OUT OF RANGE (${flagged.length})',
      style: const pw.TextStyle(
        fontSize: 8.2,
        fontWeight: pw.FontWeight.bold,
        color: _alertFg,
        letterSpacing: 0.4,
      ),
    );

    if (flagged.length <= 10) {
      return [
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: pw.BoxDecoration(
            color: _alertBg,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(color: _borderStrong, width: 1.2),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              header,
              pw.SizedBox(height: 3),
              for (final metric in flagged) buildRow(metric),
            ],
          ),
        ),
      ];
    }

    return [
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 4),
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
    return pw.Wrap(
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'DATA SOURCES',
              style: const pw.TextStyle(
                fontSize: 8.2,
                fontWeight: pw.FontWeight.bold,
                color: _text,
                letterSpacing: 0.5,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Table(
              border: pw.TableBorder.all(color: _border, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.2),
                1: pw.FlexColumnWidth(1.4),
                2: pw.FlexColumnWidth(0.9),
                3: pw.FlexColumnWidth(1.8),
              },
              children: [
                pw.TableRow(
                  repeat: true,
                  decoration: const pw.BoxDecoration(color: _primaryLight),
                  children: [
                    _tableHeaderCell('Source'),
                    _tableHeaderCell('Type'),
                    _tableHeaderCell('Readings', align: pw.TextAlign.right),
                    _tableHeaderCell('Date Coverage'),
                  ],
                ),
                for (var i = 0; i < sources.length; i++)
                  pw.TableRow(
                    decoration: i.isOdd
                        ? const pw.BoxDecoration(color: _surfaceAlt)
                        : const pw.BoxDecoration(color: PdfColors.white),
                    children: [
                      _tableCell(sources[i].sourceName),
                      _tableCell(sources[i].sourceType.formalLabel),
                      _tableCell(
                        '${sources[i].readingCount}',
                        align: pw.TextAlign.right,
                      ),
                      _tableCell(
                        _dateSpan(
                          sources[i].earliestDate,
                          sources[i].latestDate,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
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
            'No matching results found',
            style: const pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            _safe(
              'No results matched the selected period (${_humanizeDateRange(data.dateRangeLabel)}), sources, or metrics for ${data.profileName}.',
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
      if (i > 0) widgets.add(pw.SizedBox(height: 8));
      if (panel.metrics.length <= 6) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(panel.panelName, panel.metrics.length),
                  pw.SizedBox(height: 3.5),
                  _buildSnapshotTable(panel.metrics),
                ],
              ),
            ],
          ),
        );
      } else {
        widgets.add(_buildPanelBanner(panel.panelName, panel.metrics.length));
        widgets.add(pw.SizedBox(height: 3.5));
        widgets.add(_buildSnapshotTable(panel.metrics));
      }
    }
    return widgets;
  }

  pw.Widget _buildPanelBanner(String panelName, int metricCount) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: const pw.BoxDecoration(
        color: _primaryLight,
        border: pw.Border(left: pw.BorderSide(color: _primary, width: 3)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _safe(panelName),
            style: const pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: _text,
            ),
          ),
          pw.Text(
            metricCount == 1 ? '1 metric' : '$metricCount metrics',
            style: const pw.TextStyle(fontSize: 8.2, color: _muted),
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
        1: pw.FlexColumnWidth(1.6),
        2: pw.FlexColumnWidth(1.4),
        3: pw.FlexColumnWidth(0.95),
        4: pw.FlexColumnWidth(1.15),
        5: pw.FlexColumnWidth(1.55),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _surfaceAlt),
          children: [
            _tableHeaderCell('Metric', verticalPadding: 3.5),
            _tableHeaderCell('Latest Value', verticalPadding: 3.5),
            _tableHeaderCell('Reference', verticalPadding: 3.5),
            _tableHeaderCell('Status', verticalPadding: 3.5),
            _tableHeaderCell('Date', verticalPadding: 3.5),
            _tableHeaderCell('Source', verticalPadding: 3.5),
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
        _tableCell(section.displayName, bold: abnormal, verticalPadding: 3.5),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                _safe(_humanizeUnits(latest.formattedWithUnit)),
                style: pw.TextStyle(
                  fontSize: 8.2,
                  fontWeight: abnormal
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                  color: abnormal ? _alertFg : _text,
                ),
              ),
              if (subLabel != null)
                pw.Text(
                  _safe(_humanizeUnits(subLabel)),
                  style: const pw.TextStyle(fontSize: 6.8, color: _muted),
                ),
            ],
          ),
        ),
        _tableCell(
          _humanizeUnits(latest.rangeLabel ?? '-'),
          bold: abnormal,
          verticalPadding: 3.5,
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
          child: pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: _statusBadgeOrDash(latest, fontSize: 7.0),
          ),
        ),
        _tableCell(
          _formatHumanDate(latest.date),
          bold: abnormal,
          verticalPadding: 3.5,
        ),
        _tableCell(latest.sourceName, bold: abnormal, verticalPadding: 3.5),
      ],
    );
  }

  List<pw.Widget> _buildTrendSummarySections(List<PdfReportPanelGroup> panels) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final panel = panels[i];
      if (i > 0) widgets.add(pw.SizedBox(height: 8));
      if (panel.metrics.isNotEmpty) {
        widgets.add(
          pw.Wrap(
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _buildPanelBanner(panel.panelName, panel.metrics.length),
                  pw.SizedBox(height: 5),
                  _buildTrendMetricCard(panel.metrics.first),
                ],
              ),
            ],
          ),
        );
        widgets.add(pw.SizedBox(height: 6));
        for (var j = 1; j < panel.metrics.length; j++) {
          widgets.add(
            pw.Wrap(children: [_buildTrendMetricCard(panel.metrics[j])]),
          );
          widgets.add(pw.SizedBox(height: 6));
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
    final isSingleReading = section.points.length == 1;
    final showMultiStats = !section.isQualitativeOnly && !isSingleReading;

    final cardContent = pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(10, 7, 10, 7),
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
                    _safe('Converted to ${_humanizeUnits(section.unit)}'),
                    style: const pw.TextStyle(
                      fontSize: 7,
                      fontWeight: pw.FontWeight.bold,
                      color: _text,
                    ),
                  ),
                ),
              ],
              if (_statusLabel(section.latestPoint).isNotEmpty)
                _statusBadge(section.latestPoint),
            ],
          ),
          if (showMultiStats) ...[
            pw.SizedBox(height: 6),
            _buildTrendStatsRow(section),
          ],
          if (!section.isQualitativeOnly && numericPoints.length >= 2) ...[
            pw.SizedBox(height: 7),
            _buildVectorTrendChart(numericPoints),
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
              0: pw.FlexColumnWidth(1.15),
              1: pw.FlexColumnWidth(1.6),
              2: pw.FlexColumnWidth(1.3),
              3: pw.FlexColumnWidth(0.9),
              4: pw.FlexColumnWidth(1.55),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _surfaceAlt),
                children: [
                  _tableHeaderCell('Date', fontSize: 7.5, verticalPadding: 3.5),
                  _tableHeaderCell(
                    'Value',
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    'Reference',
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    'Status',
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                  _tableHeaderCell(
                    'Source',
                    fontSize: 7.5,
                    verticalPadding: 3.5,
                  ),
                ],
              ),
              for (final point in recentPoints.reversed)
                pw.TableRow(
                  decoration: point.isAbnormal
                      ? const pw.BoxDecoration(color: _alertBg)
                      : null,
                  children: [
                    _tableCell(
                      _formatHumanDate(point.date),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3.2,
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            _safe(_humanizeUnits(point.formattedWithUnit)),
                            style: pw.TextStyle(
                              fontSize: 7.5,
                              fontWeight: point.isAbnormal
                                  ? pw.FontWeight.bold
                                  : pw.FontWeight.normal,
                              color: point.isAbnormal ? _alertFg : _text,
                            ),
                          ),
                          if (point.wasConverted &&
                              point.reportedDisplay != null)
                            pw.Text(
                              _safe(
                                _humanizeUnits(
                                  'Orig: ${point.reportedDisplay}',
                                ),
                              ),
                              style: const pw.TextStyle(
                                fontSize: 6.6,
                                color: _muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    _tableCell(
                      _humanizeUnits(point.rangeLabel ?? '-'),
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3.0,
                      ),
                      child: pw.Align(
                        alignment: pw.Alignment.centerLeft,
                        child: _statusBadgeOrDash(point, fontSize: 6.8),
                      ),
                    ),
                    _tableCell(
                      point.sourceName,
                      fontSize: 7.5,
                      bold: point.isAbnormal,
                      verticalPadding: 3.2,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );

    if (latestAbnormal) {
      return pw.Container(
        decoration: const pw.BoxDecoration(
          color: PdfColors.white,
          border: pw.Border(
            left: pw.BorderSide(color: _borderStrong, width: 3.0),
            top: pw.BorderSide(color: _border, width: 0.7),
            right: pw.BorderSide(color: _border, width: 0.7),
            bottom: pw.BorderSide(color: _border, width: 0.7),
          ),
        ),
        child: cardContent,
      );
    }

    return pw.Container(
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: _border, width: 0.7),
      ),
      child: cardContent,
    );
  }

  pw.Widget _buildTrendStatsRow(PdfReportMetricSection section) {
    final s = section.stats;
    final unitText = _humanizeUnits(section.unit);
    final unitSuffix = unitText.isNotEmpty
        ? (unitText == '%' ? '%' : ' $unitText')
        : '';
    final latestText =
        section.latestPoint.numericValue != null && s.formattedLatest != null
        ? _humanizeUnits('${s.formattedLatest}$unitSuffix')
        : _humanizeUnits(section.latestPoint.formattedWithUnit);
    final deltaText = s.formattedDelta != null
        ? _humanizeUnits('${s.formattedDelta}$unitSuffix')
        : '-';
    final items = <({String label, String value})>[
      (label: 'Latest', value: latestText),
      (label: 'Min', value: s.formattedMin ?? '-'),
      (label: 'Max', value: s.formattedMax ?? '-'),
      (label: 'Avg', value: s.formattedAverage ?? '-'),
      (label: 'Vs. Prev', value: deltaText),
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
}
