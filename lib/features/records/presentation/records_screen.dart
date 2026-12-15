import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/design_tokens.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/widgets/profile_avatar.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';

class RecordsScreen extends StatelessWidget {
  const RecordsScreen({
    super.key,
    required this.activeProfile,
    required this.reportsAsync,
    required this.onImportPdf,
    required this.onRefresh,
  });

  final ProfileSummary? activeProfile;
  final AsyncValue<List<FhirDiagnosticReport>> reportsAsync;
  final VoidCallback onImportPdf;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Records'),
            if (activeProfile != null)
              Text(
                activeProfile!.displayName,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'records_import_pdf_fab',
        onPressed: onImportPdf,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Import PDF'),
      ),
      body: reportsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) {
          final message = error is AppFailure
              ? error.message
              : 'Unable to load medical records: $error';
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: onRefresh,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        },
        data: (reports) {
          if (reports.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 48,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      activeProfile == null
                          ? 'No records yet'
                          : 'No records yet for ${activeProfile!.displayName}',
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Import a lab report PDF to organize test results and track changes over time.',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              layout.pageHorizontalPadding,
              8,
              layout.pageHorizontalPadding,
              96,
            ),
            itemCount: reports.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final report = reports[index];
              final obsLabel = report.observationIds.length == 1
                  ? '1 metric'
                  : '${report.observationIds.length} metrics';

              return Card(
                child: Padding(
                  padding: EdgeInsets.all(layout.cardPadding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: context.clinicalColors.tonalCard,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          report.attachmentSha256 != null
                              ? Icons.picture_as_pdf_outlined
                              : Icons.assignment_outlined,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              report.title,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${report.provenance.sourceName} · ${formatShortDate(report.effectiveDateTime)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              obsLabel,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.primary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
