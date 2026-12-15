import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';

class StatusBanner extends StatelessWidget {
  const StatusBanner({super.key, required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final clinical = context.clinicalColors;
    final bg = isError ? clinical.alertBg : clinical.normalBg;
    final fg = isError ? clinical.alertFg : clinical.normalFg;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: fg),
      ),
    );
  }
}
