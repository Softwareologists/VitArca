import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/core/utils/date_formatters.dart';
import 'package:vitarca/core/widgets/clinical_status_badge.dart';
import 'package:vitarca/features/records/domain/records_models.dart';
import 'package:vitarca/features/records/presentation/records_controller.dart';
import 'package:vitarca/features/records/presentation/retained_pdf_viewer_sheet.dart';
import 'package:vitarca/features/records/presentation/widgets/report_detail_panel_card.dart';

class ReportDetailScreen extends ConsumerStatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.profileId,
    required this.reportId,
    this.profileDisplayName,
    this.explanationSection,
    this.contextCards,
    this.onOpenResult,
  });

  final String profileId;
  final String reportId;
  final String? profileDisplayName;
  final Widget? explanationSection;
  final Widget Function(ReportDetailData detail)? contextCards;
  final void Function(BuildContext context, IndexedObservation item)?
  onOpenResult;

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
              SizedBox(height: layout.sectionSpacing),
              ?widget.explanationSection,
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
              ?widget.contextCards?.call(detail),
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
                  ReportDetailPanelCard(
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
                    onOpenResult: (item) =>
                        widget.onOpenResult?.call(context, item),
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
