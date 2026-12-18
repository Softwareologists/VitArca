import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';

/// The Overview card that opens the visit preparation.
class VisitPrepCard extends StatelessWidget {
  const VisitPrepCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('visit_prep_card'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(context.layoutTokens.cardPadding),
          child: Row(
            children: [
              Icon(Icons.event_note_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Prepare for a visit',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      'What changed and questions for your doctor',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
