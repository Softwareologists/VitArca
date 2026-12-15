import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/widgets/clinical_status_badge.dart';
import 'package:open_health/core/widgets/profile_avatar.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';

class LatestReportCard extends StatelessWidget {
  const LatestReportCard({
    super.key,
    required this.profile,
    required this.onSeeAll,
    this.onOpenReport,
  });

  final ProfileSummary profile;
  final VoidCallback onSeeAll;
  final VoidCallback? onOpenReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final hasReport = profile.latestReportTitle != null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('latest_report_card_tap'),
        onTap: hasReport ? onOpenReport : null,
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
                      'Latest Report',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (hasReport)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                      onPressed: onSeeAll,
                      child: const Text('See all ›'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (!hasReport) ...[
                Text(
                  'No lab reports yet for ${profile.displayName}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Use Import PDF below to add blood tests, prescriptions, or diagnostic panels.',
                  style: theme.textTheme.bodySmall,
                ),
              ] else ...[
                Text(
                  profile.latestReportTitle!,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (profile.latestReportSource != null)
                      profile.latestReportSource!,
                    if (profile.latestReportDate != null)
                      formatShortDate(profile.latestReportDate!),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (profile.latestNormalCount > 0 ||
                    profile.latestAbnormalCount > 0) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (profile.latestNormalCount > 0)
                        ClinicalStatusBadge.normal(
                          colors: clinical,
                          label: '${profile.latestNormalCount} Normal',
                        ),
                      if (profile.latestAbnormalCount > 0)
                        ClinicalStatusBadge.alert(
                          colors: clinical,
                          label: '${profile.latestAbnormalCount} Out of Range',
                        ),
                    ],
                  ),
                ],
              ],
              if (!hasReport && colors.outlineVariant != Colors.transparent)
                const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }
}
