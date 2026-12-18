import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/features/explanations/presentation/report_explanation_section.dart';
import 'package:vitarca/features/insights/domain/cycle_sensitive_tests.dart';
import 'package:vitarca/features/insights/presentation/around_this_test_card.dart';
import 'package:vitarca/features/insights/presentation/compare_with_chips.dart';
import 'package:vitarca/features/insights/presentation/hba1c_comparison_card.dart';
import 'package:vitarca/features/insights/presentation/insights_controller.dart';
import 'package:vitarca/features/insights/presentation/lab_change_context_section.dart';
import 'package:vitarca/features/records/domain/records_models.dart';
import 'package:vitarca/features/trends/presentation/metric_trend_detail_screen.dart';
import 'package:vitarca/features/trends/presentation/trend_line_chart.dart';

/// Wires the insights and explanations widgets into the records and trends
/// screens, which may not import another feature's presentation files.
Widget buildReportExplanationSection(String profileId, String reportId) =>
    ReportExplanationSection(profileId: profileId, reportId: reportId);

Widget buildReportContextCards(String profileId, ReportDetailData detail) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AroundThisTestCard(
        profileId: profileId,
        drawDate: detail.report.effectiveDateTime,
        includeCycleDay: hasCycleSensitiveTest([
          for (final item in detail.observations) item.canonicalCode,
        ]),
      ),
      ReportHba1cSection(
        profileId: profileId,
        observations: detail.observations,
      ),
    ],
  );
}

Widget buildTrendLabChangeSection(String profileId, String canonicalCode) =>
    LabChangeContextSection(profileId: profileId, canonicalCode: canonicalCode);

Widget buildTrendHba1cSection(String profileId, String canonicalCode) =>
    TrendHba1cSection(profileId: profileId, canonicalCode: canonicalCode);

/// Offers the home metrics as comparison overlays on a lab trend chart. A
/// selection whose metric stops being offered is cleared.
class TrendOverlaySlot extends ConsumerWidget {
  const TrendOverlaySlot({super.key, required this.args});

  final TrendOverlaySlotArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offeredIds = ref
        .watch(
          overlayMetricIdsProvider((
            profileId: args.profileId,
            startMs: args.startMs,
            endMs: args.endMs,
          )),
        )
        .value;
    final selectedId = args.selectedMetricId;
    final selectionValid =
        selectedId != null &&
        offeredIds != null &&
        offeredIds.contains(selectedId);
    if (selectedId != null && offeredIds != null && !selectionValid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) args.onSelected(null);
      });
    }
    final series = !selectionValid
        ? null
        : ref
              .watch(
                overlaySeriesProvider((
                  profileId: args.profileId,
                  metricId: selectedId,
                  startMs: args.startMs,
                  endMs: args.endMs,
                )),
              )
              .value;
    final overlay = series == null
        ? null
        : ChartOverlay(
            label: series.label,
            unit: series.unit,
            points: [
              for (final p in series.points)
                if (!p.day.isBefore(
                      DateTime.fromMillisecondsSinceEpoch(args.startMs),
                    ) &&
                    p.day.millisecondsSinceEpoch <= args.endMs)
                  (x: p.day.millisecondsSinceEpoch.toDouble(), value: p.value),
            ],
          );
    return args.build(
      overlay,
      CompareWithChips(
        profileId: args.profileId,
        startMs: args.startMs,
        endMs: args.endMs,
        openCanonicalCode: args.canonicalCode,
        selectedMetricId: args.selectedMetricId,
        onSelected: args.onSelected,
      ),
    );
  }
}
