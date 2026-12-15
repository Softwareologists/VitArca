import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/features/import/domain/import_review_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';

Future<ObservationEditInput?> showObservationEditorSheet(
  BuildContext context, {
  ExtractedObservationDraft? existing,
  required int pageCount,
}) {
  return showModalBottomSheet<ObservationEditInput>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ObservationEditorSheet(
      existing: existing,
      pageCount: pageCount < 1 ? 1 : pageCount,
    ),
  );
}

class _ObservationEditorSheet extends StatefulWidget {
  const _ObservationEditorSheet({this.existing, required this.pageCount});

  final ExtractedObservationDraft? existing;
  final int pageCount;

  @override
  State<_ObservationEditorSheet> createState() =>
      _ObservationEditorSheetState();
}

class _ObservationEditorSheetState extends State<_ObservationEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _numericController;
  late final TextEditingController _textController;
  late final TextEditingController _unitController;
  late final TextEditingController _refLowController;
  late final TextEditingController _refHighController;
  late final TextEditingController _rawRefController;
  late bool _isNumeric;
  late int _sourcePage;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _isNumeric =
        existing == null ||
        existing.numericValue != null ||
        (existing.textValue == null || existing.textValue!.trim().isEmpty);
    _sourcePage = (existing?.sourcePage ?? 1).clamp(1, widget.pageCount);

    _labelController = TextEditingController(text: existing?.rawLabel ?? '');
    _numericController = TextEditingController(
      text: existing?.numericValue != null
          ? _formatNumber(existing!.numericValue!)
          : '',
    );
    _textController = TextEditingController(text: existing?.textValue ?? '');
    _unitController = TextEditingController(text: existing?.unit ?? '');
    _refLowController = TextEditingController(
      text: existing?.refLow != null ? _formatNumber(existing!.refLow!) : '',
    );
    _refHighController = TextEditingController(
      text: existing?.refHigh != null ? _formatNumber(existing!.refHigh!) : '',
    );
    _rawRefController = TextEditingController(
      text: existing?.rawReferenceText ?? '',
    );
  }

  @override
  void dispose() {
    _labelController.dispose();
    _numericController.dispose();
    _textController.dispose();
    _unitController.dispose();
    _refLowController.dispose();
    _refHighController.dispose();
    _rawRefController.dispose();
    super.dispose();
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final double? numericValue = _isNumeric
        ? double.tryParse(_numericController.text.trim())
        : null;
    final String? textValue = _isNumeric ? null : _textController.text.trim();
    final double? refLow =
        _isNumeric && _refLowController.text.trim().isNotEmpty
        ? double.tryParse(_refLowController.text.trim())
        : null;
    final double? refHigh =
        _isNumeric && _refHighController.text.trim().isNotEmpty
        ? double.tryParse(_refHighController.text.trim())
        : null;

    Navigator.of(context).pop(
      ObservationEditInput(
        rawLabel: _labelController.text.trim(),
        numericValue: numericValue,
        textValue: textValue,
        unit: _unitController.text.trim().isEmpty
            ? null
            : _unitController.text.trim(),
        refLow: refLow,
        refHigh: refHigh,
        rawReferenceText: _rawRefController.text.trim().isEmpty
            ? null
            : _rawRefController.text.trim(),
        sourcePage: _sourcePage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isNew = widget.existing == null;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        layout.pageHorizontalPadding,
        0,
        layout.pageHorizontalPadding,
        bottomInset + 24,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isNew ? 'Add Test Result' : 'Edit Test Result',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Numeric'),
                  selected: _isNumeric,
                  onSelected: (_) => setState(() => _isNumeric = true),
                ),
                ChoiceChip(
                  label: const Text('Text / Qualitative'),
                  selected: !_isNumeric,
                  onSelected: (_) => setState(() => _isNumeric = false),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _labelController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Test Name *',
                hintText: 'e.g. Fasting Glucose',
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please enter a test name.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            if (_isNumeric) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _numericController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Value *',
                        hintText: 'e.g. 95',
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return 'Required';
                        if (double.tryParse(raw) == null) {
                          return 'Invalid number';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _unitController,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        hintText: 'e.g. mg/dL',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _refLowController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Ref Low',
                        hintText: 'e.g. 70',
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return null;
                        if (double.tryParse(raw) == null) {
                          return 'Invalid number';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _refHighController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Ref High',
                        hintText: 'e.g. 99',
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return null;
                        final high = double.tryParse(raw);
                        if (high == null) {
                          return 'Invalid number';
                        }
                        final low = double.tryParse(
                          _refLowController.text.trim(),
                        );
                        if (low != null && low > high) {
                          return 'Must be >= Ref Low';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rawRefController,
                decoration: const InputDecoration(
                  labelText: 'Reference Text (Optional)',
                  hintText: 'e.g. 70 - 99 or < 100',
                ),
              ),
            ] else ...[
              TextFormField(
                controller: _textController,
                decoration: const InputDecoration(
                  labelText: 'Result *',
                  hintText: 'e.g. Negative, Reactive, Normal',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a result.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rawRefController,
                decoration: const InputDecoration(
                  labelText: 'Expected / Reference (Optional)',
                  hintText: 'e.g. Negative',
                ),
              ),
            ],
            if (widget.pageCount > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _sourcePage,
                decoration: const InputDecoration(labelText: 'Source Page'),
                items: [
                  for (var p = 1; p <= widget.pageCount; p++)
                    DropdownMenuItem<int>(value: p, child: Text('Page $p')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _sourcePage = value);
                  }
                },
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submit,
              child: Text(isNew ? 'Add Result' : 'Apply Changes'),
            ),
          ],
        ),
      ),
    );
  }
}
