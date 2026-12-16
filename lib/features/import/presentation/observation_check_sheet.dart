import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/presentation/observation_edit_form.dart';
import 'package:vitarca/features/import/presentation/pdf_import_controller.dart';
import 'package:vitarca/features/import/presentation/source_page_view.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

/// Opens the Check sheet: the source page above the entry's fields, with
/// Approve, Save and Previous / Next over the entries that need attention.
///
/// While the keyboard is open the sheet takes the full height, drops its title
/// and gives the page a larger share, so the page stays readable on small
/// phones.
Future<void> showObservationCheckSheet(
  BuildContext context, {
  required String observationId,
  required IngestedPdfDocument document,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ObservationCheckSheet(
      initialObservationId: observationId,
      document: document,
    ),
  );
}

class _ObservationCheckSheet extends ConsumerStatefulWidget {
  const _ObservationCheckSheet({
    required this.initialObservationId,
    required this.document,
  });

  final String initialObservationId;
  final IngestedPdfDocument document;

  @override
  ConsumerState<_ObservationCheckSheet> createState() =>
      _ObservationCheckSheetState();
}

class _ObservationCheckSheetState
    extends ConsumerState<_ObservationCheckSheet> {
  late String _currentId;
  var _formKey = GlobalKey<ObservationEditFormState>();
  var _dirty = false;

  @override
  void initState() {
    super.initState();
    _currentId = widget.initialObservationId;
  }

  List<ExtractedObservationDraft> _observations() =>
      ref.read(pdfImportControllerProvider).draft?.observations ?? const [];

  void _showEntry(String id) {
    setState(() {
      _currentId = id;
      _formKey = GlobalKey<ObservationEditFormState>();
      _dirty = false;
    });
  }

  void _advance() {
    final next = nextFlaggedId(_observations(), _currentId, wrap: true);
    if (next == null) {
      Navigator.of(context).pop();
    } else {
      _showEntry(next);
    }
  }

  void _approve() {
    ref
        .read(pdfImportControllerProvider.notifier)
        .approveObservation(_currentId);
    _advance();
  }

  void _save() {
    final input = _formKey.currentState?.validateAndBuild();
    if (input == null) return;
    ref
        .read(pdfImportControllerProvider.notifier)
        .updateObservation(_currentId, input);
    _advance();
  }

  void _handleFormChanged() {
    final dirty = _formKey.currentState?.isDirty ?? false;
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = bottomInset > 0;

    final all =
        ref.watch(pdfImportControllerProvider).draft?.observations ??
        const <ExtractedObservationDraft>[];
    final obs = all.where((o) => o.id == _currentId).firstOrNull;
    if (obs == null) return const SizedBox.shrink();

    final needsAttention = observationNeedsAttention(obs);
    final (:position, :total) = flaggedPosition(all, _currentId);
    final counter = total == 0
        ? null
        : position != null
        ? '$position of $total flagged'
        : '$total flagged';
    final previousId = previousFlaggedId(all, _currentId);
    final nextId = nextFlaggedId(all, _currentId);

    return FractionallySizedBox(
      key: const ValueKey('observation_check_sheet'),
      heightFactor: keyboardOpen ? 1 : 0.92,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          12 + bottomInset,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!keyboardOpen)
                        Text('Check result', style: theme.textTheme.titleLarge),
                      if (counter != null)
                        Text(counter, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: keyboardOpen ? 3 : 5,
              child: SourcePageView(
                key: ValueKey('page-${obs.id}'),
                document: widget.document,
                renderPage: (pageNumber) => ref
                    .read(pdfImportControllerProvider.notifier)
                    .renderSourcePage(pageNumber),
                initialPage: obs.sourcePage,
                highlightSnippet: obs.sourceSnippet,
                highlightLabel: obs.rawLabel,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              flex: keyboardOpen ? 2 : 4,
              child: SingleChildScrollView(
                child: ObservationEditForm(
                  key: _formKey,
                  existing: obs,
                  pageCount: widget.document.pages.length,
                  onChanged: _handleFormChanged,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous flagged',
                  onPressed: _dirty || previousId == null
                      ? null
                      : () => _showEntry(previousId),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      if (needsAttention)
                        TextButton.icon(
                          onPressed: _dirty || !obs.hasValue ? null : _approve,
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Approve'),
                        ),
                      FilledButton(onPressed: _save, child: const Text('Save')),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Next flagged',
                  onPressed: _dirty || nextId == null
                      ? null
                      : () => _showEntry(nextId),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
