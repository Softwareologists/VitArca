import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/presentation/observation_edit_form.dart';
import 'package:vitarca/features/import/presentation/pdf_import_controller.dart';
import 'package:vitarca/features/import/presentation/source_page_view.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

/// Opens the Check page: the source page above the entry's fields, with
/// Approve, Save and Previous / Next over the entries that need attention.
///
/// While the keyboard is open the page gives the source page a larger share,
/// so it stays readable on small phones. Closing the page by back or the close
/// button asks before discarding unsaved edits.
Future<void> openObservationCheckPage(
  BuildContext context, {
  required String observationId,
  required IngestedPdfDocument document,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _ObservationCheckPage(
        initialObservationId: observationId,
        document: document,
      ),
    ),
  );
}

class _ObservationCheckPage extends ConsumerStatefulWidget {
  const _ObservationCheckPage({
    required this.initialObservationId,
    required this.document,
  });

  final String initialObservationId;
  final IngestedPdfDocument document;

  @override
  ConsumerState<_ObservationCheckPage> createState() =>
      _ObservationCheckPageState();
}

class _ObservationCheckPageState extends ConsumerState<_ObservationCheckPage> {
  late String _currentId;
  var _formKey = GlobalKey<ObservationEditFormState>();
  var _dirty = false;
  var _confirmingClose = false;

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
    final current = _observations().where((o) => o.id == _currentId);
    final wasFlagged =
        current.isNotEmpty && observationNeedsAttention(current.first);
    ref
        .read(pdfImportControllerProvider.notifier)
        .updateObservation(_currentId, input);
    if (wasFlagged) {
      _advance();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Closes the page, asking first when the form has unsaved edits.
  Future<void> _requestClose() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    if (_confirmingClose) return;
    _confirmingClose = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    _confirmingClose = false;
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _handleFormChanged() {
    final dirty = _formKey.currentState?.isDirty ?? false;
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    final all =
        ref.watch(pdfImportControllerProvider).draft?.observations ??
        const <ExtractedObservationDraft>[];
    final obs = all.where((o) => o.id == _currentId).firstOrNull;
    if (obs == null) return const Scaffold();

    final needsAttention = observationNeedsAttention(obs);
    final (:position, :total) = flaggedPosition(all, _currentId);
    final counter = total == 0
        ? null
        : position != null
        ? '$position of $total flagged'
        : '$total flagged';
    final previousId = previousFlaggedId(all, _currentId);
    final nextId = nextFlaggedId(all, _currentId);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        key: const ValueKey('observation_check_page'),
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: _requestClose,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Check result'),
              if (counter != null)
                Text(counter, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              layout.pageHorizontalPadding,
              8,
              layout.pageHorizontalPadding,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                if (_dirty)
                  Text(
                    'Save or cancel to move on',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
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
                              onPressed: _dirty || !obs.hasValue
                                  ? null
                                  : _approve,
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Approve'),
                            ),
                          FilledButton(
                            onPressed: _save,
                            child: const Text('Save'),
                          ),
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
        ),
      ),
    );
  }
}
