import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/widgets/clinical_status_badge.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

class ObservationReviewCard extends StatelessWidget {
  const ObservationReviewCard({
    super.key,
    required this.observation,
    required this.interpretation,
    required this.onCheck,
    required this.onRemove,
    required this.onApprove,
  });

  final ExtractedObservationDraft observation;
  final ObservationInterpretation? interpretation;
  final VoidCallback onCheck;
  final VoidCallback onRemove;
  final VoidCallback onApprove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final needsAttention = observationNeedsAttention(observation);
    final hasNormalizedAlias =
        observation.canonicalName != null &&
        observation.canonicalName!.trim().toLowerCase() !=
            observation.rawLabel.trim().toLowerCase();

    final valueText = _formatObservationValue(observation);
    final rangeText = _formatReferenceRange(observation);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.cardRadius),
        side: BorderSide(
          color: needsAttention ? clinical.reviewFg : colors.outlineVariant,
          width: needsAttention ? 1.5 : 1,
        ),
      ),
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
                        observation.rawLabel,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (hasNormalizedAlias) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Matched to ${observation.canonicalName}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (needsAttention)
                  ClinicalStatusBadge.review(
                    colors: clinical,
                    label: 'Check value',
                  )
                else if (interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interpretation,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    valueText,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: observation.hasValue
                          ? colors.onSurface
                          : clinical.alertFg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (rangeText != null)
                  Flexible(
                    child: Text(
                      rangeText,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            if (needsAttention && observation.reviewReasons.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: clinical.reviewBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  observation.reviewReasons.join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: clinical.reviewFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'Page ${observation.sourcePage}',
                  style: theme.textTheme.bodySmall,
                ),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      if (needsAttention)
                        TextButton.icon(
                          onPressed: observation.hasValue ? onApprove : null,
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Approve'),
                        ),
                      OutlinedButton.icon(
                        onPressed: onCheck,
                        icon: const Icon(Icons.fact_check_outlined, size: 17),
                        label: const Text('Check'),
                      ),
                      IconButton(
                        tooltip: 'Remove result',
                        onPressed: onRemove,
                        icon: Icon(Icons.delete_outline, color: colors.error),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  static String _formatObservationValue(ExtractedObservationDraft obs) {
    if (obs.numericValue != null) {
      final numText = _formatNumber(obs.numericValue!);
      final unit = obs.unit?.trim();
      return (unit != null && unit.isNotEmpty) ? '$numText $unit' : numText;
    }
    if (obs.textValue != null && obs.textValue!.trim().isNotEmpty) {
      final unit = obs.unit?.trim();
      final text = obs.textValue!.trim();
      return (unit != null && unit.isNotEmpty) ? '$text $unit' : text;
    }
    return 'Missing value';
  }

  static String? _formatReferenceRange(ExtractedObservationDraft obs) {
    if (obs.refLow != null && obs.refHigh != null) {
      return 'Ref: ${_formatNumber(obs.refLow!)} – ${_formatNumber(obs.refHigh!)}';
    }
    if (obs.refHigh != null) {
      return 'Ref: ≤ ${_formatNumber(obs.refHigh!)}';
    }
    if (obs.refLow != null) {
      return 'Ref: ≥ ${_formatNumber(obs.refLow!)}';
    }
    final raw = obs.rawReferenceText?.trim();
    if (raw != null && raw.isNotEmpty) {
      return 'Ref: $raw';
    }
    return null;
  }
}
