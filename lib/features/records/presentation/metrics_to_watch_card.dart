import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_types.dart';

class MetricsToWatchCard extends StatelessWidget {
  const MetricsToWatchCard({
    super.key,
    required this.metrics,
    required this.onSeeTrends,
  });

  final List<ProfileMetricOverview> metrics;
  final VoidCallback onSeeTrends;

  @override
  Widget build(BuildContext context) {
    final watchItems = metrics.where(_isFlagged).take(3).toList();
    if (watchItems.isEmpty) {
      return const SizedBox.shrink();
    }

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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Metrics to Watch',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  onPressed: onSeeTrends,
                  child: const Text('Trends ›'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < watchItems.length; i++) ...[
              if (i > 0) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: colors.outlineVariant),
                const SizedBox(height: 10),
              ],
              _WatchMetricRow(item: watchItems[i], clinical: clinical),
            ],
          ],
        ),
      ),
    );
  }

  static bool _isFlagged(ProfileMetricOverview item) {
    final interp = item.interpretation;
    return interp != null &&
        interp != ObservationInterpretation.normal &&
        interp != ObservationInterpretation.unknown;
  }
}

class _WatchMetricRow extends StatelessWidget {
  const _WatchMetricRow({required this.item, required this.clinical});

  final ProfileMetricOverview item;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valueDisplay = item.latestValue != null
        ? _formatNumber(item.latestValue!)
        : (item.latestValueText ?? '—');

    final isLow =
        item.interpretation == ObservationInterpretation.low ||
        item.interpretation == ObservationInterpretation.criticalLow;
    final statusLabel = isLow ? 'Below range' : 'Above range';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.displayName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.observationCount == 1
                    ? '1 reading'
                    : '${item.observationCount} readings',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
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
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                children: [
                  TextSpan(text: valueDisplay),
                  if (item.unit != null && item.unit!.isNotEmpty)
                    TextSpan(
                      text: ' ${item.unit}',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              statusLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                color: clinical.alertFg,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
