import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/normalization/metric_display_formatter.dart';
import 'package:open_health/core/normalization/unit_preferences.dart';
import 'package:open_health/core/normalization/unit_preferences_providers.dart';
import 'package:open_health/core/widgets/clinical_status_badge.dart';
import 'package:open_health/core/widgets/profile_avatar.dart';
import 'package:open_health/features/records/domain/records_models.dart';
import 'package:open_health/features/records/presentation/records_controller.dart';
import 'package:open_health/features/records/presentation/retained_pdf_viewer_sheet.dart';

class ReportDetailScreen extends ConsumerStatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.profileId,
    required this.reportId,
    this.profileDisplayName,
  });

  final String profileId;
  final String reportId;
  final String? profileDisplayName;

  @override
  ConsumerState<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends ConsumerState<ReportDetailScreen> {
  ReportDetailFilter _filter = ReportDetailFilter.all;
  final Set<String> _collapsedPanels = <String>{};
  final Set<String> _expandedObservationIds = <String>{};

  void _togglePanel(String panelName) {
    setState(() {
      if (!_collapsedPanels.remove(panelName)) {
        _collapsedPanels.add(panelName);
      }
    });
  }

  void _toggleObservation(String obsId) {
    setState(() {
      if (!_expandedObservationIds.remove(obsId)) {
        _expandedObservationIds.add(obsId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final args = (profileId: widget.profileId, reportId: widget.reportId);
    final detailAsync = ref.watch(reportDetailProvider(args));
    final service = ref.watch(recordsServiceProvider);
    final unitPreferences = ref.watch(effectiveUnitPreferencesProvider);
    final formatter = ref.watch(metricDisplayFormatterProvider);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Report Detail'),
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
              : 'Unable to load report: $error';
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(reportDetailProvider(args)),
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
                      Icons.assignment_late_outlined,
                      size: 44,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Report not found',
                      style: theme.textTheme.titleMedium,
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

          final filteredPanels = service.filterPanels(detail.panels, _filter);

          return ListView(
            padding: EdgeInsets.fromLTRB(
              layout.pageHorizontalPadding,
              8,
              layout.pageHorizontalPadding,
              32,
            ),
            children: [
              _ReportSummaryHeaderCard(detail: detail),
              if (detail.hasRetainedPdf || detail.isDiscardedLabPdf) ...[
                SizedBox(height: layout.sectionSpacing),
                _AttachmentBanner(
                  detail: detail,
                  onViewPdf: () => showRetainedPdfViewerSheet(
                    context,
                    report: detail.report,
                    recordsService: service,
                  ),
                ),
              ],
              SizedBox(height: layout.sectionSpacing),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _DetailFilterChip(
                      label: 'All (${detail.observations.length})',
                      selected: _filter == ReportDetailFilter.all,
                      onSelected: () =>
                          setState(() => _filter = ReportDetailFilter.all),
                    ),
                    const SizedBox(width: 8),
                    _DetailFilterChip(
                      label: 'Out of Range (${detail.abnormalCount})',
                      selected: _filter == ReportDetailFilter.outOfRange,
                      onSelected: () => setState(
                        () => _filter = ReportDetailFilter.outOfRange,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _DetailFilterChip(
                      label: 'Normal (${detail.normalCount})',
                      selected: _filter == ReportDetailFilter.normal,
                      onSelected: () =>
                          setState(() => _filter = ReportDetailFilter.normal),
                    ),
                  ],
                ),
              ),
              SizedBox(height: layout.sectionSpacing),
              if (filteredPanels.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No results match the selected filter.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (var i = 0; i < filteredPanels.length; i++) ...[
                  if (i > 0) SizedBox(height: layout.sectionSpacing),
                  _PanelCard(
                    panel: filteredPanels[i],
                    detail: detail,
                    collapsed: _collapsedPanels.contains(
                      filteredPanels[i].panelName,
                    ),
                    expandedObservationIds: _expandedObservationIds,
                    clinical: clinical,
                    unitPreferences: unitPreferences,
                    formatter: formatter,
                    onTogglePanel: () =>
                        _togglePanel(filteredPanels[i].panelName),
                    onToggleObservation: _toggleObservation,
                  ),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _ReportSummaryHeaderCard extends StatelessWidget {
  const _ReportSummaryHeaderCard({required this.detail});

  final ReportDetailData detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final report = detail.report;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(report.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${report.provenance.sourceName} · ${formatShortDate(report.effectiveDateTime)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: clinical.tonalCard,
                    borderRadius: BorderRadius.circular(layout.chipRadius),
                  ),
                  child: Text(
                    recordSourceTypeLabel(report.provenance.sourceType),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (detail.normalCount > 0)
                  ClinicalStatusBadge.normal(
                    colors: clinical,
                    label: '${detail.normalCount} Normal',
                  ),
                if (detail.abnormalCount > 0)
                  ClinicalStatusBadge.alert(
                    colors: clinical,
                    label: '${detail.abnormalCount} Out of Range',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentBanner extends StatelessWidget {
  const _AttachmentBanner({required this.detail, required this.onViewPdf});

  final ReportDetailData detail;
  final VoidCallback onViewPdf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;

    if (detail.hasRetainedPdf) {
      final meta = detail.attachmentMeta;
      final sizeLabel = meta != null
          ? formatAttachmentSize(meta.originalSizeBytes)
          : null;
      return FilledButton(
        key: const ValueKey('view_original_pdf_button'),
        onPressed: onViewPdf,
        child: Row(
          children: [
            const Icon(Icons.picture_as_pdf_outlined, size: 20),
            const SizedBox(width: 10),
            const Expanded(child: Text('View Original PDF')),
            if (sizeLabel != null)
              Text(
                sizeLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: clinical.primaryActionFg.withValues(alpha: 0.9),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('discarded_pdf_notice'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Original PDF not kept',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  'Extracted results remain stored in structured FHIR format.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailFilterChip extends StatelessWidget {
  const _DetailFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.panel,
    required this.detail,
    required this.collapsed,
    required this.expandedObservationIds,
    required this.clinical,
    required this.unitPreferences,
    required this.formatter,
    required this.onTogglePanel,
    required this.onToggleObservation,
  });

  final ReportObservationPanel panel;
  final ReportDetailData detail;
  final bool collapsed;
  final Set<String> expandedObservationIds;
  final AppClinicalColors clinical;
  final UnitPreferences unitPreferences;
  final MetricDisplayFormatter formatter;
  final VoidCallback onTogglePanel;
  final ValueChanged<String> onToggleObservation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTogglePanel,
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            panel.panelName,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '(${panel.observations.length})',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (panel.abnormalCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: clinical.alertBg,
                        borderRadius: BorderRadius.circular(layout.chipRadius),
                      ),
                      child: Text(
                        '${panel.abnormalCount} flagged',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: clinical.alertFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    collapsed
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (!collapsed)
            for (var i = 0; i < panel.observations.length; i++) ...[
              Divider(height: 1, color: colors.outlineVariant),
              _ObservationRow(
                item: panel.observations[i],
                detail: detail,
                expanded: expandedObservationIds.contains(
                  panel.observations[i].observation.id,
                ),
                clinical: clinical,
                unitPreferences: unitPreferences,
                formatter: formatter,
                onTap: () =>
                    onToggleObservation(panel.observations[i].observation.id),
              ),
            ],
        ],
      ),
    );
  }
}

class _ObservationRow extends StatelessWidget {
  const _ObservationRow({
    required this.item,
    required this.detail,
    required this.expanded,
    required this.clinical,
    required this.unitPreferences,
    required this.formatter,
    required this.onTap,
  });

  final IndexedObservation item;
  final ReportDetailData detail;
  final bool expanded;
  final AppClinicalColors clinical;
  final UnitPreferences unitPreferences;
  final MetricDisplayFormatter formatter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final obs = item.observation;
    final rawLabel = obs.code.text?.trim();
    final showLabLabel =
        rawLabel != null &&
        rawLabel.isNotEmpty &&
        rawLabel.toLowerCase() != item.canonicalDisplayName.toLowerCase();

    final abnormal = isAbnormalInterpretation(item.interpretation);
    final formatted = formatter.formatIndexedObservation(
      item,
      preferences: unitPreferences,
    );
    final valueDisplay = formatted.formattedValueWithUnit;

    final hasRangeBar =
        formatted.displayValue != null &&
        (formatted.displayRefLow != null || formatted.displayRefHigh != null);
    final qualitativeRefText = obs.referenceRange.isNotEmpty
        ? obs.referenceRange.first.text?.trim()
        : null;

    return InkWell(
      onTap: onTap,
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
                      Text(
                        item.canonicalDisplayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (showLabLabel) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Lab label: $rawLabel',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (item.interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: item.interpretation,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    valueDisplay,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: abnormal ? clinical.alertFg : colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (!hasRangeBar &&
                    qualitativeRefText != null &&
                    qualitativeRefText.isNotEmpty)
                  Flexible(
                    child: Text(
                      'Expected: $qualitativeRefText',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
            if (formatted.wasConverted &&
                formatted.reportedDisplay != null) ...[
              const SizedBox(height: 2),
              Text(
                'Reported: ${formatted.reportedDisplay}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (hasRangeBar) ...[
              const SizedBox(height: 10),
              _ObservationRangeBar(
                key: ValueKey('range_bar_${obs.id}'),
                value: formatted.displayValue!,
                low: formatted.displayRefLow,
                high: formatted.displayRefHigh,
                unit: formatted.displayUnit ?? '',
                abnormal: abnormal,
                rawRefText: formatted.wasConverted ? null : qualitativeRefText,
                clinical: clinical,
              ),
            ],
            if (expanded) ...[
              const SizedBox(height: 10),
              _ExpandedObservationMetadata(
                item: item,
                detail: detail,
                clinical: clinical,
                refText: qualitativeRefText,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ObservationRangeBar extends StatelessWidget {
  const _ObservationRangeBar({
    super.key,
    required this.value,
    required this.low,
    required this.high,
    required this.unit,
    required this.abnormal,
    required this.rawRefText,
    required this.clinical,
  });

  final double value;
  final double? low;
  final double? high;
  final String unit;
  final bool abnormal;
  final String? rawRefText;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final geometry = _computeGeometry(value: value, low: low, high: high);
    final rangeLabel = _formatRangeText(
      low: low,
      high: high,
      unit: unit,
      rawRefText: rawRefText,
    );
    final valueText = unit.isEmpty
        ? formatClinicalNumber(value)
        : '${formatClinicalNumber(value)} $unit';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 14,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final zoneLeftPx = geometry.zoneLeft * width;
              final zoneWidthPx = math.max(
                4.0,
                (geometry.zoneRight - geometry.zoneLeft) * width,
              );
              const markerDiameter = 12.0;
              final markerLeftPx =
                  (geometry.markerPos * width) - (markerDiameter / 2);

              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: clinical.tonalCard,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Positioned(
                    left: zoneLeftPx,
                    width: zoneWidthPx,
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: clinical.normalBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: clinical.normalFg, width: 1),
                      ),
                    ),
                  ),
                  Positioned(
                    left: markerLeftPx.clamp(
                      0.0,
                      math.max(0.0, width - markerDiameter),
                    ),
                    child: Container(
                      width: markerDiameter,
                      height: markerDiameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: abnormal ? clinical.alertFg : clinical.normalFg,
                        border: Border.all(
                          color: theme.colorScheme.surface,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                'Ref: $rangeLabel',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueText,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }

  static ({double zoneLeft, double zoneRight, double markerPos})
  _computeGeometry({required double value, double? low, double? high}) {
    if (low != null && high != null && high > low) {
      final span = high - low;
      final pad = span * 0.45;
      final minScale = low - pad;
      final maxScale = high + pad;
      final total = math.max(maxScale - minScale, 0.001);
      return (
        zoneLeft: ((low - minScale) / total).clamp(0.0, 1.0),
        zoneRight: ((high - minScale) / total).clamp(0.0, 1.0),
        markerPos: ((value - minScale) / total).clamp(0.03, 0.97),
      );
    }

    if (high != null) {
      final baseMin = high > 0 && value >= 0
          ? 0.0
          : math.min(value, high) - math.max(high.abs() * 0.45, 1.0);
      final maxScale = high > 0
          ? math.max(high * 1.45, value * 1.1)
          : high + math.max(high.abs() * 0.45, 1.0);
      final total = math.max(maxScale - baseMin, 0.001);
      return (
        zoneLeft: 0.0,
        zoneRight: ((high - baseMin) / total).clamp(0.15, 0.85),
        markerPos: ((value - baseMin) / total).clamp(0.03, 0.97),
      );
    }

    final effectiveLow = low!;
    final minScale = effectiveLow > 0
        ? math.max(0.0, effectiveLow - math.max(effectiveLow * 0.45, 1.0))
        : effectiveLow - math.max(effectiveLow.abs() * 0.45, 1.0);
    final maxScale = math.max(
      effectiveLow + math.max(effectiveLow.abs() * 0.6, 1.0),
      value + math.max(value.abs() * 0.1, 1.0),
    );
    final total = math.max(maxScale - minScale, 0.001);
    return (
      zoneLeft: ((effectiveLow - minScale) / total).clamp(0.15, 0.85),
      zoneRight: 1.0,
      markerPos: ((value - minScale) / total).clamp(0.03, 0.97),
    );
  }

  static String _formatRangeText({
    double? low,
    double? high,
    required String unit,
    String? rawRefText,
  }) {
    if (rawRefText != null && rawRefText.isNotEmpty) {
      return rawRefText;
    }
    final suffix = unit.isEmpty ? '' : ' $unit';
    if (low != null && high != null) {
      return '${formatClinicalNumber(low)} - ${formatClinicalNumber(high)}$suffix';
    }
    if (high != null) {
      return '≤ ${formatClinicalNumber(high)}$suffix';
    }
    if (low != null) {
      return '≥ ${formatClinicalNumber(low)}$suffix';
    }
    return '';
  }
}

class _ExpandedObservationMetadata extends StatelessWidget {
  const _ExpandedObservationMetadata({
    required this.item,
    required this.detail,
    required this.clinical,
    this.refText,
  });

  final IndexedObservation item;
  final ReportDetailData detail;
  final AppClinicalColors clinical;
  final String? refText;

  @override
  Widget build(BuildContext context) {
    final hasLoinc = !item.canonicalCode.startsWith('custom:');
    final origQty = item.observation.valueQuantity;
    final showNormalized =
        origQty != null &&
        item.normalizedValue != null &&
        item.normalizedUnit != null &&
        origQty.unit.trim() != item.normalizedUnit!.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasLoinc)
            _MetaRow(label: 'LOINC Code', value: item.canonicalCode),
          if (showNormalized) ...[
            if (hasLoinc) const SizedBox(height: 6),
            _MetaRow(
              label: 'Normalized',
              value:
                  '${formatClinicalNumber(item.normalizedValue!)} ${item.normalizedUnit}',
            ),
          ],
          if (refText != null && refText!.isNotEmpty) ...[
            if (hasLoinc || showNormalized) const SizedBox(height: 6),
            _MetaRow(label: 'Reference Text', value: refText!),
          ],
          if (hasLoinc || showNormalized || (refText?.isNotEmpty ?? false))
            const SizedBox(height: 6),
          _MetaRow(
            label: 'Source',
            value:
                '${recordSourceTypeLabel(detail.report.provenance.sourceType)} · ${detail.report.provenance.sourceName}',
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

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
