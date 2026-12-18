import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/core/utils/date_formatters.dart';
import 'package:vitarca/features/insights/domain/health_insight_models.dart';
import 'package:vitarca/features/insights/domain/home_readings.dart';
import 'package:vitarca/features/insights/presentation/insights_controller.dart';

/// Weight and steps at the last two draws of a test. Hidden unless the test
/// has two numeric results and both draws have a value to show.
class LabChangeContextSection extends ConsumerWidget {
  const LabChangeContextSection({
    super.key,
    required this.profileId,
    required this.canonicalCode,
  });

  final String profileId;
  final String canonicalCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final change = ref
        .watch(
          labChangeContextProvider((
            profileId: profileId,
            canonicalCode: canonicalCode,
          )),
        )
        .value;
    if (change == null) return const SizedBox.shrink();
    final rows = <(ContextLine?, ContextLine?)>[
      (change.weightPrevious, change.weightLatest),
      (change.stepsPrevious, change.stepsLatest),
    ].where((pair) => pair.$1 != null && pair.$2 != null).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final previousDate = formatShortDate(readingTime(change.previous));
    final latestDate = formatShortDate(readingTime(change.latest));

    return Padding(
      padding: EdgeInsets.only(top: layout.sectionSpacing),
      child: Card(
        key: const ValueKey('lab_change_context_section'),
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Between your last two tests',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                '$previousDate to $latestDate',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final (previous, latest) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          previous!.label,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      Text(
                        '${previous.formattedValue} to ${latest!.formattedValue}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
