import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/unit_preferences_providers.dart';
import 'package:open_health/core/widgets/clinical_status_badge.dart';
import 'package:open_health/core/widgets/profile_avatar.dart';
import 'package:open_health/features/trends/domain/trend_models.dart';
import 'package:open_health/features/trends/presentation/trend_line_chart.dart';
import 'package:open_health/features/trends/presentation/trends_controller.dart';

class MetricTrendDetailScreen extends ConsumerStatefulWidget {
  const MetricTrendDetailScreen({
    super.key,
    required this.profileId,
    required this.canonicalCode,
    required this.onOpenReport,
    this.profileDisplayName,
  });

  final String profileId;
  final String canonicalCode;
  final ValueChanged<String> onOpenReport;
  final String? profileDisplayName;

  @override
  ConsumerState<MetricTrendDetailScreen> createState() =>
      _MetricTrendDetailScreenState();
}

class _MetricTrendDetailScreenState
    extends ConsumerState<MetricTrendDetailScreen> {
  TrendTimeRange _range = TrendTimeRange.all;
  int? _selectedPointIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final args = (
      profileId: widget.profileId,
      canonicalCode: widget.canonicalCode,
      range: _range,
    );
    final detailAsync = ref.watch(metricTrendDetailProvider(args));
    final title = detailAsync.valueOrNull?.displayName ?? 'Metric Trend';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            if (widget.profileDisplayName != null)
              Text(
                widget.profileDisplayName!,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) {
          final message = error is AppFailure
              ? error.message
              : 'Unable to load metric trend: $error';
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(metricTrendDetailProvider(args)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        },
        data: (detail) {
          if (detail == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.show_chart_rounded,
                      size: 44,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No readings found for this metric',
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView(
            padding: EdgeInsets.fromLTRB(
              layout.pageHorizontalPadding,
              8,
              layout.pageHorizontalPadding,
              32,
            ),
            children: [
              _LatestSummaryCard(detail: detail, clinical: clinical),
              SizedBox(height: layout.sectionSpacing),
              _ChartSectionCard(
                detail: detail,
                range: _range,
                selectedIndex: _selectedPointIndex,
                clinical: clinical,
                onRangeChanged: (nextRange) {
                  setState(() {
                    _range = nextRange;
                    _selectedPointIndex = null;
                  });
                },
                onUnitChanged: (unit) {
                  setState(() {
                    _selectedPointIndex = null;
                  });
                  ref
                      .read(unitPreferencesControllerProvider.notifier)
                      .setMetricUnit(detail.canonicalCode, unit);
                },
                onSelectPoint: (index) {
                  setState(() {
                    _selectedPointIndex = index;
                  });
                  final point = detail.visiblePoints[index];
                  _showNumericInspectSheet(context, point);
                },
                onTapQualitative: (reading) =>
                    _showQualitativeInspectSheet(context, detail, reading),
              ),
              if (detail.allPoints.isNotEmpty) ...[
                SizedBox(height: layout.sectionSpacing),
                _ReadingsListCard(
                  detail: detail,
                  clinical: clinical,
                  onTapReading: (point) {
                    final visibleIdx = detail.visiblePoints.indexOf(point);
                    if (visibleIdx >= 0) {
                      setState(() {
                        _selectedPointIndex = visibleIdx;
                      });
                    }
                    _showNumericInspectSheet(context, point);
                  },
                ),
              ],
              if (detail.unplottedReadings.isNotEmpty) ...[
                SizedBox(height: layout.sectionSpacing),
                _UnplottedReadingsCard(
                  readings: detail.unplottedReadings,
                  onOpenReport: widget.onOpenReport,
                ),
              ],
              if (detail.hasMixedUnitSources) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Values reported in other units are converted to ${detail.activeUnit}. Reference ranges come from each lab\'s report.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _showNumericInspectSheet(BuildContext context, TrendDataPoint point) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _ReadingInspectSheet(
        date: point.date,
        valueDisplay: point.formattedValue,
        unit: point.unit,
        interpretation: point.interpretation,
        asReportedDisplay: point.reportedDisplay,
        wasConverted: point.wasConverted,
        labRangeDisplay: point.labRangeDisplay ?? 'Not provided',
        sourceName: point.sourceName,
        reportTitle: point.reportTitle ?? 'Standalone reading',
        sourceType: point.sourceType,
        reportId: point.reportId,
        onOpenReport: point.reportId != null
            ? () {
                Navigator.of(sheetContext).pop();
                widget.onOpenReport(point.reportId!);
              }
            : null,
      ),
    );
  }

  void _showQualitativeInspectSheet(
    BuildContext context,
    MetricTrendDetail detail,
    QualitativeTrendReading reading,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _ReadingInspectSheet(
        date: reading.date,
        valueDisplay: reading.valueText,
        unit: null,
        interpretation: reading.interpretation,
        asReportedDisplay: reading.valueText,
        wasConverted: false,
        labRangeDisplay: reading.expectedText ?? 'Not provided',
        sourceName: reading.sourceName,
        reportTitle: reading.reportTitle ?? 'Standalone reading',
        sourceType: reading.sourceType,
        reportId: reading.reportId,
        onOpenReport: reading.reportId != null
            ? () {
                Navigator.of(sheetContext).pop();
                widget.onOpenReport(reading.reportId!);
              }
            : null,
      ),
    );
  }
}

class _LatestSummaryCard extends StatelessWidget {
  const _LatestSummaryCard({required this.detail, required this.clinical});

  final MetricTrendDetail detail;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    final latestNumeric = detail.latestPoint;
    final latestQual = detail.qualitativeReadings.isNotEmpty
        ? detail.qualitativeReadings.last
        : null;
    final latestUnplotted = detail.unplottedReadings.isNotEmpty
        ? detail.unplottedReadings.last
        : null;

    final DateTime? latestDate =
        latestNumeric?.date ?? latestQual?.date ?? latestUnplotted?.date;
    final String valueText =
        latestNumeric?.formattedValue ??
        latestQual?.valueText ??
        latestUnplotted?.rawValueDisplay ??
        '—';
    final String? unitText = latestNumeric?.unit;
    final ObservationInterpretation? interp =
        latestNumeric?.interpretation ?? latestQual?.interpretation;

    final readingsLabel = detail.totalReadingCount == 1
        ? '1 reading'
        : '${detail.totalReadingCount} readings';
    final sourcesLabel = detail.distinctSourceCount == 1
        ? '1 source'
        : '${detail.distinctSourceCount} sources';

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (latestDate != null)
                        Text(
                          'LATEST · ${formatShortDate(latestDate).toUpperCase()}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 4),
                      RichText(
                        text: TextSpan(
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          children: [
                            TextSpan(text: valueText),
                            if (unitText != null && unitText.isNotEmpty)
                              TextSpan(
                                text: ' $unitText',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (interp != null) ...[
                  const SizedBox(width: 8),
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interp,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                if (detail.formattedDelta != null &&
                    detail.previousDate != null)
                  Text(
                    '${detail.deltaPositive == true ? '▲' : '▼'} '
                    '${detail.formattedDelta} since ${_formatMonthYear(detail.previousDate!)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (detail.latestRangeLabel != null)
                  Text(
                    'Range ${detail.latestRangeLabel}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                Text(
                  '$readingsLabel · $sourcesLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartSectionCard extends StatelessWidget {
  const _ChartSectionCard({
    required this.detail,
    required this.range,
    required this.selectedIndex,
    required this.clinical,
    required this.onRangeChanged,
    required this.onUnitChanged,
    required this.onSelectPoint,
    required this.onTapQualitative,
  });

  final MetricTrendDetail detail;
  final TrendTimeRange range;
  final int? selectedIndex;
  final AppClinicalColors clinical;
  final ValueChanged<TrendTimeRange> onRangeChanged;
  final ValueChanged<String> onUnitChanged;
  final ValueChanged<int> onSelectPoint;
  final ValueChanged<QualitativeTrendReading> onTapQualitative;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (detail.kind == TrendMetricKind.numeric) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final r in TrendTimeRange.values)
                        ChoiceChip(
                          key: ValueKey('trend_range_${r.label}'),
                          label: Text(r.label),
                          visualDensity: VisualDensity.compact,
                          selected: range == r,
                          onSelected: (_) => onRangeChanged(r),
                        ),
                    ],
                  ),
                  if (detail.availableUnits.length > 1)
                    SegmentedButton<String>(
                      key: const ValueKey('trend_unit_segmented'),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      segments: [
                        for (final u in detail.availableUnits)
                          ButtonSegment<String>(
                            value: u,
                            label: Text(u, key: ValueKey('trend_unit_$u')),
                          ),
                      ],
                      selected: {detail.activeUnit},
                      onSelectionChanged: (selection) {
                        if (selection.isNotEmpty) {
                          onUnitChanged(selection.first);
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (detail.kind == TrendMetricKind.qualitative)
              _QualitativeTimelineView(
                readings: detail.qualitativeReadings,
                clinical: clinical,
                onTapReading: onTapQualitative,
              )
            else if (detail.kind == TrendMetricKind.unconvertibleOnly)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: clinical.tonalCard,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'These readings use units that cannot be converted for charting. Review the original values below.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              )
            else if (detail.visiblePoints.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  children: [
                    Text(
                      'No readings in this period',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      key: const ValueKey('trend_show_all_button'),
                      onPressed: () => onRangeChanged(TrendTimeRange.all),
                      child: const Text('Show all'),
                    ),
                  ],
                ),
              )
            else ...[
              MetricTrendChart(
                detail: detail,
                selectedIndex: selectedIndex,
                onSelectPoint: onSelectPoint,
              ),
              if (detail.isSingleReading) ...[
                const SizedBox(height: 10),
                _ChartHintBanner(
                  message:
                      'Only one reading so far. Import another report with ${detail.displayName} to see a trend.',
                  clinical: clinical,
                ),
              ] else if (!detail.hasAnyReferenceRange) ...[
                const SizedBox(height: 10),
                _ChartHintBanner(
                  message: 'These reports didn\'t include a reference range, so readings aren\'t marked high or low.',
                  clinical: clinical,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChartHintBanner extends StatelessWidget {
  const _ChartHintBanner({required this.message, required this.clinical});

  final String message;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 17,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _QualitativeTimelineView extends StatelessWidget {
  const _QualitativeTimelineView({
    required this.readings,
    required this.clinical,
    required this.onTapReading,
  });

  final List<QualitativeTrendReading> readings;
  final AppClinicalColors clinical;
  final ValueChanged<QualitativeTrendReading> onTapReading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < readings.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 18,
                    height: 2,
                    color: theme.colorScheme.outlineVariant,
                    margin: const EdgeInsets.only(bottom: 18),
                  ),
                InkWell(
                  key: ValueKey(
                    'trend_qualitative_chip_${readings[i].observationId}',
                  ),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onTapReading(readings[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: readings[i].isFlagged
                                ? clinical.reviewBg
                                : clinical.normalBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            readings[i].valueText,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: readings[i].isFlagged
                                  ? clinical.reviewFg
                                  : clinical.normalFg,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _formatMonthYear(readings[i].date),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Text results aren\'t plotted. Values the lab flagged are highlighted.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ReadingsListCard extends StatelessWidget {
  const _ReadingsListCard({
    required this.detail,
    required this.clinical,
    required this.onTapReading,
  });

  final MetricTrendDetail detail;
  final AppClinicalColors clinical;
  final ValueChanged<TrendDataPoint> onTapReading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final newestFirst = detail.allPoints.reversed.toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Readings', style: theme.textTheme.titleMedium),
                Text('Newest first', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          for (final point in newestFirst) ...[
            Divider(height: 1, color: colors.outlineVariant),
            InkWell(
              key: ValueKey('trend_reading_row_${point.observationId}'),
              onTap: () => onTapReading(point),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatShortDate(point.date),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            point.sourceName,
                            style: theme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            children: [
                              TextSpan(text: point.formattedValue),
                              if (point.unit.isNotEmpty)
                                TextSpan(
                                  text: ' ${point.unit}',
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (point.wasConverted)
                          Text(
                            'reported ${point.reportedDisplay}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),
                    if (point.status != TrendPointStatus.noRange)
                      ClinicalStatusBadge.fromInterpretation(
                        colors: clinical,
                        interpretation:
                            point.interpretation ??
                            _statusToFallbackInterpretation(point.status),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static ObservationInterpretation _statusToFallbackInterpretation(
    TrendPointStatus status,
  ) {
    return switch (status) {
      TrendPointStatus.high => ObservationInterpretation.high,
      TrendPointStatus.low => ObservationInterpretation.low,
      TrendPointStatus.criticalHigh => ObservationInterpretation.criticalHigh,
      TrendPointStatus.criticalLow => ObservationInterpretation.criticalLow,
      TrendPointStatus.normal => ObservationInterpretation.normal,
      TrendPointStatus.noRange => ObservationInterpretation.unknown,
    };
  }
}

class _UnplottedReadingsCard extends StatelessWidget {
  const _UnplottedReadingsCard({
    required this.readings,
    required this.onOpenReport,
  });

  final List<UnplottedTrendReading> readings;
  final ValueChanged<String> onOpenReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      key: const ValueKey('trend_unplotted_card'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text('Not plotted', style: theme.textTheme.titleMedium),
          ),
          for (final item in readings.reversed) ...[
            Divider(height: 1, color: colors.outlineVariant),
            InkWell(
              key: ValueKey('trend_unplotted_row_${item.observationId}'),
              onTap: item.reportId != null
                  ? () => onOpenReport(item.reportId!)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${formatShortDate(item.date)} · ${item.sourceName}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(item.reason, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      item.rawValueDisplay,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadingInspectSheet extends StatelessWidget {
  const _ReadingInspectSheet({
    required this.date,
    required this.valueDisplay,
    required this.unit,
    required this.interpretation,
    required this.asReportedDisplay,
    required this.wasConverted,
    required this.labRangeDisplay,
    required this.sourceName,
    required this.reportTitle,
    required this.sourceType,
    required this.reportId,
    required this.onOpenReport,
  });

  final DateTime date;
  final String valueDisplay;
  final String? unit;
  final ObservationInterpretation? interpretation;
  final String asReportedDisplay;
  final bool wasConverted;
  final String labRangeDisplay;
  final String sourceName;
  final String reportTitle;
  final RecordSourceType sourceType;
  final String? reportId;
  final VoidCallback? onOpenReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatShortDate(date).toUpperCase(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      RichText(
                        text: TextSpan(
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          children: [
                            TextSpan(text: valueDisplay),
                            if (unit != null && unit!.isNotEmpty)
                              TextSpan(
                                text: ' $unit',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interpretation,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: clinical.tonalCard,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _InspectDetailRow(
                    label: 'As reported',
                    value: wasConverted
                        ? '$asReportedDisplay (converted)'
                        : asReportedDisplay,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: 'Lab\'s range',
                    value: labRangeDisplay,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(label: 'Source', value: sourceName),
                  const SizedBox(height: 8),
                  _InspectDetailRow(label: 'Report', value: reportTitle),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: 'Origin',
                    value: _sourceTypeLabel(sourceType),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ),
                if (onOpenReport != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('inspect_open_report_button'),
                      onPressed: onOpenReport,
                      child: const Text('Open report'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _sourceTypeLabel(RecordSourceType type) {
    return switch (type) {
      RecordSourceType.labPdf => 'Lab PDF',
      RecordSourceType.vendorDevice => 'Device',
      RecordSourceType.healthConnect => 'Health Connect',
      RecordSourceType.healthKit => 'Apple Health',
      RecordSourceType.fhirImport => 'FHIR Import',
      RecordSourceType.manual => 'Manual',
    };
  }
}

class _InspectDetailRow extends StatelessWidget {
  const _InspectDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

String _formatMonthYear(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = date.toLocal();
  return '${months[local.month - 1]} ${local.year}';
}
