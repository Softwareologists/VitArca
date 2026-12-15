import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/widgets/clinical_status_badge.dart';
import 'package:open_health/core/widgets/profile_avatar.dart';
import 'package:open_health/features/import/domain/import_review_models.dart';
import 'package:open_health/features/import/presentation/observation_editor_sheet.dart';
import 'package:open_health/features/import/presentation/observation_review_card.dart';
import 'package:open_health/features/import/presentation/pdf_import_controller.dart';
import 'package:open_health/features/import/presentation/source_page_inspector_sheet.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';

class PdfImportReviewScreen extends ConsumerStatefulWidget {
  const PdfImportReviewScreen({
    super.key,
    required this.targetProfile,
    this.onClose,
  });

  final ProfileSummary targetProfile;
  final void Function(CommittedReportImport? result)? onClose;

  @override
  ConsumerState<PdfImportReviewScreen> createState() =>
      _PdfImportReviewScreenState();
}

class _PdfImportReviewScreenState extends ConsumerState<PdfImportReviewScreen> {
  final _titleController = TextEditingController();
  final _vendorController = TextEditingController();
  Object? _syncedDraftKey;
  bool _isConfirmingDiscard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_startInitialPick());
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  void _closeScreen([CommittedReportImport? committed]) {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose(committed);
    } else {
      Navigator.of(context).pop(committed);
    }
  }

  Future<void> _startInitialPick() async {
    final picked = await ref
        .read(pdfImportControllerProvider.notifier)
        .pickAndExtract();
    if (!picked && mounted) {
      _closeScreen();
    }
  }

  Future<void> _pickAnotherPdf() async {
    await ref.read(pdfImportControllerProvider.notifier).pickAndExtract();
  }

  void _syncMetadataControllers(PdfImportState state) {
    final draft = state.draft;
    if (draft == null) {
      _syncedDraftKey = null;
      return;
    }
    final key = '${state.fileName ?? ''}:${draft.strategyUsed.wireValue}';
    if (_syncedDraftKey == key) return;
    _syncedDraftKey = key;
    if (_titleController.text != draft.reportTitle) {
      _titleController.text = draft.reportTitle;
    }
    if (_vendorController.text != draft.vendorName) {
      _vendorController.text = draft.vendorName;
    }
  }

  Future<void> _confirmDiscard() async {
    if (_isConfirmingDiscard) return;
    _isConfirmingDiscard = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Discard Import?'),
          content: const Text(
            'Any extracted results and edits will be discarded. Nothing has been saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep Editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) {
        ref.read(pdfImportControllerProvider.notifier).discard();
        _closeScreen();
      }
    } finally {
      _isConfirmingDiscard = false;
    }
  }

  Future<void> _pickReportDate(DateTime? current) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current?.toLocal() ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null && mounted) {
      ref
          .read(pdfImportControllerProvider.notifier)
          .updateReportDate(
            DateTime.utc(picked.year, picked.month, picked.day),
          );
    }
  }

  Future<void> _openSourceInspector({
    int initialPage = 1,
    String? highlightSnippet,
  }) async {
    final state = ref.read(pdfImportControllerProvider);
    final doc = state.document;
    if (doc == null) return;
    await showSourcePageInspectorSheet(
      context,
      document: doc,
      renderPage: (pageNumber) => ref
          .read(pdfImportControllerProvider.notifier)
          .renderSourcePage(pageNumber),
      initialPage: initialPage,
      highlightSnippet: highlightSnippet,
    );
  }

  Future<void> _addObservation(int pageCount) async {
    final input = await showObservationEditorSheet(
      context,
      pageCount: pageCount,
    );
    if (input != null && mounted) {
      ref.read(pdfImportControllerProvider.notifier).addObservation(input);
    }
  }

  Future<void> _editObservation(
    ExtractedObservationDraft existing,
    int pageCount,
  ) async {
    final input = await showObservationEditorSheet(
      context,
      existing: existing,
      pageCount: pageCount,
    );
    if (input != null && mounted) {
      ref
          .read(pdfImportControllerProvider.notifier)
          .updateObservation(existing.id, input);
    }
  }

  void _removeObservation(ExtractedObservationDraft obs) {
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final removed = controller.removeObservation(obs.id);
    if (removed == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${removed.removed.rawLabel}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              controller.insertObservationAt(removed.index, removed.removed);
            },
          ),
        ),
      );
  }

  Future<void> _saveAndClose() async {
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final result = await controller.commit(patientId: widget.targetProfile.id);
    if (!mounted) return;

    result.when(
      success: (committed) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        _closeScreen(committed);
      },
      failure: (error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pdfImportControllerProvider);
    _syncMetadataControllers(state);

    final isReviewing = state.stage == PdfImportStage.reviewing;

    return PopScope(
      canPop: !isReviewing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isReviewing) {
          unawaited(_confirmDiscard());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Cancel import',
            icon: const Icon(Icons.close_rounded),
            onPressed: isReviewing
                ? _confirmDiscard
                : () {
                    ref.read(pdfImportControllerProvider.notifier).discard();
                    _closeScreen();
                  },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Review Lab Report'),
              Text(
                'For ${widget.targetProfile.displayName}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            if (isReviewing && state.document != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton.icon(
                  onPressed: () => _openSourceInspector(),
                  icon: const Icon(Icons.pageview_outlined, size: 18),
                  label: const Text('Source'),
                ),
              ),
          ],
        ),
        bottomNavigationBar: isReviewing
            ? _buildBottomBar(context, state)
            : null,
        body: _buildBody(context, state),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PdfImportState state) {
    switch (state.stage) {
      case PdfImportStage.idle:
      case PdfImportStage.picking:
      case PdfImportStage.extracting:
      case PdfImportStage.saving:
        return _buildProgressState(context, state);
      case PdfImportStage.error:
        return _buildErrorState(context, state);
      case PdfImportStage.reviewing:
        return _buildReviewState(context, state);
    }
  }

  Widget _buildProgressState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(layout.pageHorizontalPadding + 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 18),
                Text(
                  state.statusMessage ?? 'Preparing PDF...',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                if (state.fileName != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    state.fileName!,
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    return Center(
      child: Padding(
        padding: EdgeInsets.all(layout.pageHorizontalPadding + 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 40,
                  color: clinical.alertFg,
                ),
                const SizedBox(height: 12),
                Text(
                  'Unable to Extract Results',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  state.errorMessage ?? 'Could not read results from this PDF.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _pickAnotherPdf,
                  child: const Text('Choose Another PDF'),
                ),
                if (state.canStartManualEntry) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => ref
                        .read(pdfImportControllerProvider.notifier)
                        .startManualEntry(),
                    child: const Text('Enter Results Manually'),
                  ),
                ],
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    ref.read(pdfImportControllerProvider.notifier).discard();
                    _closeScreen();
                  },
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewState(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;
    final draft = state.draft!;
    final controller = ref.read(pdfImportControllerProvider.notifier);
    final pageCount = state.document?.pages.length ?? 1;
    final reviewCount = state.reviewCount;

    final visibleObservations = state.filterLowConfidenceOnly
        ? draft.observations.where(observationNeedsAttention).toList()
        : draft.observations;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        layout.pageHorizontalPadding,
        8,
        layout.pageHorizontalPadding,
        24,
      ),
      children: [
        _buildSummaryCard(
          context,
          draft: draft,
          reviewCount: reviewCount,
          filterLowConfidenceOnly: state.filterLowConfidenceOnly,
          onToggleFilter: controller.setFilterLowConfidenceOnly,
        ),
        SizedBox(height: layout.sectionSpacing),
        _buildMetadataCard(context, draft: draft, controller: controller),
        SizedBox(height: layout.sectionSpacing + 4),
        Row(
          children: [
            Expanded(
              child: Text(
                'Test Results (${draft.observations.length})',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: () => _addObservation(pageCount),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Result'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (draft.observations.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    'No test results yet',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap Add Result above to enter values from your lab report.',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else if (visibleObservations.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No results left to check. Turn off the filter to view all ${draft.observations.length} results.',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          for (final obs in visibleObservations) ...[
            ObservationReviewCard(
              key: ValueKey(obs.id),
              observation: obs,
              interpretation: controller.evaluateInterpretation(obs),
              onEdit: () => _editObservation(obs, pageCount),
              onRemove: () => _removeObservation(obs),
              onInspectPage: () => _openSourceInspector(
                initialPage: obs.sourcePage,
                highlightSnippet: obs.sourceSnippet,
              ),
            ),
            const SizedBox(height: 10),
          ],
        SizedBox(height: layout.sectionSpacing),
        Card(
          child: Column(
            children: [
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  'Keep original PDF',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Save a compressed copy of this PDF with the report',
                  style: theme.textTheme.bodySmall,
                ),
                value: state.retainPdf,
                onChanged: controller.setRetainPdf,
              ),
              Divider(height: 1, color: colors.outlineVariant),
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  'Remember lab format',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Speed up future imports from this lab',
                  style: theme.textTheme.bodySmall,
                ),
                value: state.learnTemplate,
                onChanged: controller.setLearnTemplate,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required ParsedReportDraft draft,
    required int reviewCount,
    required bool filterLowConfidenceOnly,
    required ValueChanged<bool> onToggleFilter,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final strategyLabel = switch (draft.strategyUsed) {
      ExtractionStrategy.learnedTemplate => 'Matched saved lab format',
      ExtractionStrategy.localLlm => 'Extracted on this device',
      ExtractionStrategy.byokLlm => 'Extracted with your AI provider',
      ExtractionStrategy.heuristic => 'Extracted automatically',
    };

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    strategyLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (reviewCount > 0)
                  ClinicalStatusBadge.review(
                    colors: clinical,
                    label: '$reviewCount need check',
                  )
                else if (draft.observations.isNotEmpty)
                  ClinicalStatusBadge.normal(
                    colors: clinical,
                    label: 'All ${draft.observations.length} look good',
                  ),
              ],
            ),
            if (reviewCount > 0) ...[
              const SizedBox(height: 10),
              FilterChip(
                label: Text('Needs check ($reviewCount)'),
                selected: filterLowConfidenceOnly,
                onSelected: onToggleFilter,
              ),
            ],
            if (draft.warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final warning in draft.warnings.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $warning', style: theme.textTheme.bodySmall),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetadataCard(
    BuildContext context, {
    required ParsedReportDraft draft,
    required PdfImportController controller,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Report Details', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextFormField(
              controller: _titleController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Report Title *',
                hintText: 'e.g. Complete Blood Count',
              ),
              onChanged: controller.updateReportTitle,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _vendorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Lab / Source Name',
                hintText: 'e.g. Quest Diagnostics',
              ),
              onChanged: controller.updateVendorName,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _pickReportDate(draft.reportDate),
                    child: Container(
                      constraints: BoxConstraints(
                        minHeight: layout.minTouchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: clinical.tonalCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              draft.reportDate != null
                                  ? formatShortDate(draft.reportDate!)
                                  : 'Report Date (Optional)',
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: draft.reportDate != null
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (draft.reportDate != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Clear report date',
                    onPressed: () => controller.updateReportDate(null),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, PdfImportState state) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: layout.pageHorizontalPadding,
            vertical: 12,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _confirmDiscard,
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: state.canSave ? _saveAndClose : null,
                  child: const Text('Confirm & Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
