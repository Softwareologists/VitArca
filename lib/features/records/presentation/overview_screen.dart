import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/records/presentation/active_profile_card.dart';
import 'package:open_health/features/records/presentation/latest_report_card.dart';
import 'package:open_health/features/records/presentation/metrics_to_watch_card.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.activeProfile,
    required this.metricsAsync,
    required this.onSwitchProfile,
    required this.onExport,
    required this.onSeeAllRecords,
    this.onOpenLatestReport,
    required this.onSeeTrends,
    this.onOpenMetric,
    required this.onImportPdf,
  });

  final ProfileSummary? activeProfile;
  final AsyncValue<List<ProfileMetricOverview>> metricsAsync;
  final VoidCallback onSwitchProfile;
  final VoidCallback onExport;
  final VoidCallback onSeeAllRecords;
  final VoidCallback? onOpenLatestReport;
  final VoidCallback onSeeTrends;
  final ValueChanged<String>? onOpenMetric;
  final VoidCallback onImportPdf;

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;
    final profile = activeProfile;
    final metrics = metricsAsync.valueOrNull ?? const <ProfileMetricOverview>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Overview'),
        actions: [
          if (profile != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
                onPressed: onExport,
                icon: const Icon(Icons.ios_share_rounded, size: 17),
                label: const Text('Export'),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'overview_import_pdf_fab',
        onPressed: onImportPdf,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Import PDF'),
      ),
      body: profile == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                8,
                layout.pageHorizontalPadding,
                96,
              ),
              children: [
                ActiveProfileCard(profile: profile, onTap: onSwitchProfile),
                SizedBox(height: layout.sectionSpacing),
                LatestReportCard(
                  profile: profile,
                  onSeeAll: onSeeAllRecords,
                  onOpenReport: onOpenLatestReport,
                ),
                SizedBox(height: layout.sectionSpacing),
                MetricsToWatchCard(
                  metrics: metrics,
                  onSeeTrends: onSeeTrends,
                  onOpenMetric: onOpenMetric,
                ),
              ],
            ),
    );
  }
}
