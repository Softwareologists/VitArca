import 'dart:math' as math;

import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/normalization/clinical_panel_order.dart';
import 'package:vitarca/core/normalization/custom_unit_alignment.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/metric_display_formatter.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/specimen_tag_policy.dart';
import 'package:vitarca/core/normalization/status_vocabulary.dart';
import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/trends/domain/trend_models.dart';

class TrendsService {
  TrendsService({
    required this.recordRepository,
    required this.metricNormalizer,
    required this.formatter,
    this.knowledgeBase,
    DateTime Function()? nowProvider,
  }) : _nowProvider = nowProvider ?? DateTime.now;

  final FhirRecordRepository recordRepository;
  final MetricNormalizer metricNormalizer;
  final MetricDisplayFormatter formatter;
  final LoincKnowledgeBase? knowledgeBase;
  final DateTime Function() _nowProvider;

  Future<Result<TrendsOverviewData>> loadTrendsOverview({
    required String profileId,
    required UnitPreferences preferences,
    TrendFilterMode filter = TrendFilterMode.all,
  }) async {
    final obsResult = await recordRepository.listObservationsForProfile(
      profileId,
    );
    if (obsResult is Failure<List<IndexedObservation>>) {
      return Failure(obsResult.error);
    }
    final observations = [
      for (final obs in (obsResult as Success<List<IndexedObservation>>).value)
        if (!nonTrendMetricCodes.contains(obs.canonicalCode)) obs,
    ];

    final grouped = <String, List<IndexedObservation>>{};
    for (final obs in observations) {
      grouped
          .putIfAbsent(obs.canonicalCode, () => <IndexedObservation>[])
          .add(obs);
    }

    final tagPolicy = SpecimenTagPolicy(
      observed: [
        for (final obs in observations)
          (obs.canonicalDisplayName, obs.specimen),
      ],
      knowledgeBase: knowledgeBase,
    );
    final allCards = <TrendMetricCardData>[];
    for (final entry in grouped.entries) {
      final card = _buildCardData(
        canonicalCode: entry.key,
        observations: entry.value,
        preferences: preferences,
        tagPolicy: tagPolicy,
      );
      allCards.add(card);
    }

    final totalCount = allCards.length;
    final flaggedCount = allCards.where((c) => c.isFlagged).length;

    final visibleCards = filter == TrendFilterMode.outOfRange
        ? allCards.where((c) => c.isFlagged).toList()
        : allCards;

    final byPanel = <String, List<TrendMetricCardData>>{};
    for (final card in visibleCards) {
      byPanel
          .putIfAbsent(card.panelName, () => <TrendMetricCardData>[])
          .add(card);
    }

    final sortedPanels = byPanel.keys.toList()..sort(_comparePanelNames);
    final panels = <TrendPanelGroup>[];
    for (final panelName in sortedPanels) {
      final cards = byPanel[panelName]!
        ..sort((a, b) => b.latestDate.compareTo(a.latestDate));
      panels.add(
        TrendPanelGroup(
          panelName: panelName,
          metrics: List<TrendMetricCardData>.unmodifiable(cards),
        ),
      );
    }

    return Success(
      TrendsOverviewData(
        panels: List<TrendPanelGroup>.unmodifiable(panels),
        totalMetricCount: totalCount,
        flaggedMetricCount: flaggedCount,
      ),
    );
  }

  Future<Result<MetricTrendDetail?>> loadMetricDetail({
    required String profileId,
    required String canonicalCode,
    required UnitPreferences preferences,
    TrendTimeRange range = TrendTimeRange.all,
  }) async {
    final obsResult = await recordRepository.getObservationsByCanonicalCode(
      profileId: profileId,
      canonicalCode: canonicalCode,
    );
    if (obsResult is Failure<List<IndexedObservation>>) {
      return Failure(obsResult.error);
    }
    final observations = (obsResult as Success<List<IndexedObservation>>).value;
    if (observations.isEmpty) {
      return const Success(null);
    }

    final reportsResult = await recordRepository.listReportsForProfile(
      profileId,
    );
    if (reportsResult is Failure<List<FhirDiagnosticReport>>) {
      return Failure(reportsResult.error);
    }
    final reports =
        (reportsResult as Success<List<FhirDiagnosticReport>>).value;
    final reportTitleById = <String, String>{
      for (final report in reports) report.id: report.title,
    };

    final sortedObs = List<IndexedObservation>.from(observations)
      ..sort(
        (a, b) => a.observation.effectiveDateTime.compareTo(
          b.observation.effectiveDateTime,
        ),
      );

    final def = metricNormalizer.definitionForCode(canonicalCode);
    final overviewsResult = await recordRepository.listMetricSeriesOverviews(
      profileId,
    );
    final overviews = overviewsResult is Success<List<ProfileMetricOverview>>
        ? overviewsResult.value
        : const <ProfileMetricOverview>[];
    final tagPolicy = SpecimenTagPolicy(
      observed: [
        for (final overview in overviews)
          (overview.displayName, overview.specimen),
      ],
      knowledgeBase: knowledgeBase,
    );
    final latestObs = sortedObs.last;
    final displayName = tagPolicy.label(
      def?.canonicalName ?? latestObs.canonicalDisplayName,
      latestObs.specimen,
    );
    final panelName = resolvePanelName(
      definition: def,
      sectionPanel: latestObs.sectionPanel,
      loincClass: knowledgeBase?.byCode(canonicalCode)?.loincClass,
    );
    final availableUnits = def != null ? def.supportedUnits : const <String>[];

    String? anchorCustomUnit;
    var seriesObs = sortedObs;
    if (def == null) {
      final aligned = alignCustomUnits(sortedObs, metricNormalizer);
      anchorCustomUnit = aligned.unit;
      seriesObs = aligned.items;
    }

    final activeUnit = def != null
        ? formatter.resolveTargetUnit(
            canonicalCode: canonicalCode,
            preferences: preferences,
          )
        : (anchorCustomUnit ??
              sortedObs.last.normalizedUnit ??
              sortedObs.last.originalUnit ??
              '');

    final allPoints = <TrendDataPoint>[];
    final qualitativeReadings = <QualitativeTrendReading>[];
    final unplottedReadings = <UnplottedTrendReading>[];
    final distinctSources = <String>{};
    final distinctOriginalUnits = <String>{};

    for (final item in seriesObs) {
      final obs = item.observation;
      distinctSources.add(obs.provenance.sourceName);
      final reportId = obs.reportId;
      final reportTitle = reportId != null ? reportTitleById[reportId] : null;

      if (obs.valueQuantity == null ||
          item.normalizationStatus == ValueNormalizationStatus.qualitative) {
        final rawText = obs.valueString?.trim();
        final valueText = (rawText != null && rawText.isNotEmpty)
            ? rawText
            : '—';
        final countRange = rawText == null
            ? null
            : StatusVocabulary.parse(rawText);
        if (countRange != null && countRange.isCountRange) {
          allPoints.add(
            TrendDataPoint(
              observationId: obs.id,
              date: obs.effectiveDateTime,
              value: countRange.midpoint!,
              formattedValue: countRange.printed,
              unit: '',
              status: TrendPointStatus.noRange,
              sourceType: obs.provenance.sourceType,
              sourceName: obs.provenance.sourceName,
              wasConverted: false,
              reportedDisplay: countRange.printed,
              labRangeDisplay: _formatLabReportedRange(obs, canonicalCode),
              reportId: reportId,
              reportTitle: reportTitle,
              interpretation: item.interpretation,
            ),
          );
          continue;
        }
        final expectedText = obs.referenceRange.isNotEmpty
            ? obs.referenceRange.first.text?.trim()
            : null;
        qualitativeReadings.add(
          QualitativeTrendReading(
            observationId: obs.id,
            date: obs.effectiveDateTime,
            valueText: valueText,
            sourceType: obs.provenance.sourceType,
            sourceName: obs.provenance.sourceName,
            isFlagged: _isAbnormalInterpretation(item.interpretation),
            expectedText: expectedText,
            reportId: reportId,
            reportTitle: reportTitle,
            interpretation: item.interpretation,
          ),
        );
        continue;
      }

      final origUnit = (item.originalUnit ?? obs.valueQuantity!.unit).trim();
      final rawValDisplay = _formatRawValueWithUnit(
        item.originalValue ?? obs.valueQuantity!.value,
        origUnit,
      );

      if (item.normalizationStatus == ValueNormalizationStatus.missingUnit) {
        unplottedReadings.add(
          UnplottedTrendReading(
            observationId: obs.id,
            date: obs.effectiveDateTime,
            rawValueDisplay: rawValDisplay,
            reason: 'Missing unit on report',
            sourceType: obs.provenance.sourceType,
            sourceName: obs.provenance.sourceName,
            reportId: reportId,
            reportTitle: reportTitle,
          ),
        );
        continue;
      }

      if (item.normalizationStatus == ValueNormalizationStatus.unconvertible ||
          item.normalizedValue == null) {
        final unitLabel = origUnit.isEmpty ? 'unknown' : origUnit;
        unplottedReadings.add(
          UnplottedTrendReading(
            observationId: obs.id,
            date: obs.effectiveDateTime,
            rawValueDisplay: rawValDisplay,
            reason: activeUnit.isEmpty
                ? 'Unit "$unitLabel" cannot be converted'
                : 'Unit "$unitLabel" can\'t be shown in $activeUnit — check the '
                      'report',
            sourceType: obs.provenance.sourceType,
            sourceName: obs.provenance.sourceName,
            reportId: reportId,
            reportTitle: reportTitle,
          ),
        );
        continue;
      }

      if (def == null &&
          anchorCustomUnit != null &&
          (item.normalizedUnit ?? '').trim() != anchorCustomUnit) {
        final unitLabel = origUnit.isEmpty ? 'unknown' : origUnit;
        unplottedReadings.add(
          UnplottedTrendReading(
            observationId: obs.id,
            date: obs.effectiveDateTime,
            rawValueDisplay: rawValDisplay,
            reason: 'Unit "$unitLabel" differs from $anchorCustomUnit',
            sourceType: obs.provenance.sourceType,
            sourceName: obs.provenance.sourceName,
            reportId: reportId,
            reportTitle: reportTitle,
          ),
        );
        continue;
      }

      final formatted = formatter.formatIndexedObservation(
        item,
        preferences: preferences,
        unitOverride: activeUnit.isEmpty ? null : activeUnit,
      );
      if (formatted.displayValue == null) {
        continue;
      }

      if (origUnit.isNotEmpty) {
        distinctOriginalUnits.add(UnitNormalizer.canonicalize(origUnit));
      }

      final status = _resolvePointStatus(
        interpretation: item.interpretation,
        refLow: formatted.displayRefLow,
        refHigh: formatted.displayRefHigh,
        value: formatted.displayValue!,
      );

      allPoints.add(
        TrendDataPoint(
          observationId: obs.id,
          date: obs.effectiveDateTime,
          value: formatted.displayValue!,
          formattedValue: formatted.formattedValue,
          unit: formatted.displayUnit ?? activeUnit,
          refLow: formatted.displayRefLow,
          refHigh: formatted.displayRefHigh,
          status: status,
          sourceType: obs.provenance.sourceType,
          sourceName: obs.provenance.sourceName,
          wasConverted: formatted.wasConverted,
          reportedDisplay: formatted.reportedDisplay ?? rawValDisplay,
          labRangeDisplay: _formatLabReportedRange(obs, canonicalCode),
          reportId: reportId,
          reportTitle: reportTitle,
          interpretation: item.interpretation,
        ),
      );
    }

    List<String>? gradeLabels;
    if (allPoints.isEmpty && qualitativeReadings.isNotEmpty) {
      final readings = [
        for (final q in qualitativeReadings)
          StatusVocabulary.parse(q.valueText),
      ];
      final scale = readings.contains(null)
          ? null
          : StatusVocabulary.sharedScale(readings.whereType<StatusReading>());
      if (scale != null) {
        gradeLabels = StatusVocabulary.scaleTerms(scale);
        for (var i = 0; i < qualitativeReadings.length; i++) {
          final q = qualitativeReadings[i];
          allPoints.add(
            TrendDataPoint(
              observationId: q.observationId,
              date: q.date,
              value: readings[i]!.ranks[scale]!.toDouble(),
              formattedValue: q.valueText,
              unit: '',
              status: q.isFlagged
                  ? TrendPointStatus.high
                  : TrendPointStatus.normal,
              sourceType: q.sourceType,
              sourceName: q.sourceName,
              wasConverted: false,
              reportedDisplay: q.valueText,
              labRangeDisplay: q.expectedText,
              reportId: q.reportId,
              reportTitle: q.reportTitle,
              interpretation: q.interpretation,
            ),
          );
        }
        qualitativeReadings.clear();
      }
    }

    final kind = gradeLabels != null
        ? TrendMetricKind.graded
        : allPoints.isNotEmpty
        ? TrendMetricKind.numeric
        : (qualitativeReadings.isNotEmpty
              ? TrendMetricKind.qualitative
              : TrendMetricKind.unconvertibleOnly);

    final cutoff = _cutoffForRange(range, _nowProvider().toUtc());
    final visiblePoints = cutoff == null
        ? List<TrendDataPoint>.unmodifiable(allPoints)
        : List<TrendDataPoint>.unmodifiable(
            allPoints.where((p) => !p.date.toUtc().isBefore(cutoff)).toList(),
          );

    final geometry = _computeChartGeometry(visiblePoints);

    String? formattedDelta;
    DateTime? previousDate;
    bool? deltaPositive;
    if (allPoints.length >= 2 && gradeLabels == null) {
      final latest = allPoints.last;
      final previous = allPoints[allPoints.length - 2];
      final diff = latest.value - previous.value;
      deltaPositive = diff >= 0;
      previousDate = previous.date;
      formattedDelta = formatter.formatNumber(
        diff.abs(),
        canonicalCode: canonicalCode,
        unit: activeUnit,
      );
    }

    String? latestRangeLabel;
    if (allPoints.isNotEmpty) {
      final latest = allPoints.last;
      if (latest.refLow != null || latest.refHigh != null) {
        latestRangeLabel = formatter.formatRange(
          low: latest.refLow,
          high: latest.refHigh,
          unit: latest.unit,
          canonicalCode: canonicalCode,
        );
      }
    }

    final hasMixedUnitSources =
        allPoints.any((p) => p.wasConverted) ||
        distinctOriginalUnits.length > 1;

    return Success(
      MetricTrendDetail(
        canonicalCode: canonicalCode,
        displayName: displayName,
        panelName: panelName,
        kind: kind,
        activeUnit: activeUnit,
        availableUnits: availableUnits,
        timeRange: range,
        allPoints: List<TrendDataPoint>.unmodifiable(allPoints),
        visiblePoints: visiblePoints,
        qualitativeReadings: List<QualitativeTrendReading>.unmodifiable(
          qualitativeReadings,
        ),
        unplottedReadings: List<UnplottedTrendReading>.unmodifiable(
          unplottedReadings,
        ),
        bandSegments: gradeLabels != null
            ? const <ReferenceBandSegment>[]
            : geometry.bandSegments,
        minX: geometry.minX,
        maxX: geometry.maxX,
        minY: gradeLabels != null ? 0 : geometry.minY,
        maxY: gradeLabels != null
            ? (gradeLabels.length - 1).toDouble()
            : geometry.maxY,
        yInterval: gradeLabels != null ? 1 : geometry.yInterval,
        distinctSourceCount: distinctSources.length,
        hasMixedUnitSources: hasMixedUnitSources,
        formattedDelta: formattedDelta,
        previousDate: previousDate,
        deltaPositive: deltaPositive,
        latestRangeLabel: latestRangeLabel,
        gradeLabels: gradeLabels,
      ),
    );
  }

  TrendMetricCardData _buildCardData({
    required String canonicalCode,
    required List<IndexedObservation> observations,
    required UnitPreferences preferences,
    required SpecimenTagPolicy tagPolicy,
  }) {
    final chronological = List<IndexedObservation>.from(observations)
      ..sort(
        (a, b) => a.observation.effectiveDateTime.compareTo(
          b.observation.effectiveDateTime,
        ),
      );
    final def = metricNormalizer.definitionForCode(canonicalCode);
    final aligned = def == null
        ? alignCustomUnits(chronological, metricNormalizer)
        : null;
    final sorted = aligned?.items ?? chronological;
    final latest = sorted.last;
    final headline = sorted.lastWhere(
      (o) => o.normalizationStatus != ValueNormalizationStatus.unconvertible,
      orElse: () => latest,
    );
    final panelName = resolvePanelName(
      definition: def,
      sectionPanel: latest.sectionPanel,
      loincClass: knowledgeBase?.byCode(canonicalCode)?.loincClass,
    );
    final displayName = tagPolicy.label(
      def?.canonicalName ?? latest.canonicalDisplayName,
      latest.specimen,
    );

    final normalizedItems = sorted
        .where(
          (o) =>
              o.normalizationStatus == ValueNormalizationStatus.normalized &&
              o.normalizedValue != null,
        )
        .toList();
    final qualitativeItems = sorted
        .where(
          (o) =>
              o.observation.valueQuantity == null ||
              o.normalizationStatus == ValueNormalizationStatus.qualitative,
        )
        .toList();

    final statusReadings = <IndexedObservation, StatusReading?>{
      for (final item in qualitativeItems)
        item: StatusVocabulary.parse(item.observation.valueString ?? ''),
    };
    bool isCountRange(IndexedObservation item) =>
        statusReadings[item]?.isCountRange ?? false;
    final rangeItems = qualitativeItems.where(isCountRange).toList();
    final gradeScale =
        normalizedItems.isEmpty &&
            rangeItems.isEmpty &&
            qualitativeItems.isNotEmpty &&
            !statusReadings.values.contains(null)
        ? StatusVocabulary.sharedScale(
            statusReadings.values.whereType<StatusReading>(),
          )
        : null;
    final gradeLabels = gradeScale != null
        ? StatusVocabulary.scaleTerms(gradeScale)
        : null;

    final kind = gradeLabels != null
        ? TrendMetricKind.graded
        : (normalizedItems.isNotEmpty || rangeItems.isNotEmpty
              ? TrendMetricKind.numeric
              : (qualitativeItems.isNotEmpty
                    ? TrendMetricKind.qualitative
                    : TrendMetricKind.unconvertibleOnly));

    final latestFormatted = formatter.formatIndexedObservation(
      headline,
      preferences: preferences,
    );

    final sparkPoints = <TrendSparkPoint>[];
    if (kind == TrendMetricKind.graded) {
      final recent = qualitativeItems.length > 12
          ? qualitativeItems.sublist(qualitativeItems.length - 12)
          : qualitativeItems;
      for (final item in recent) {
        sparkPoints.add(
          TrendSparkPoint(
            x: item.observation.effectiveDateTime.millisecondsSinceEpoch
                .toDouble(),
            value: statusReadings[item]!.ranks[gradeScale]!.toDouble(),
            status: _isAbnormalInterpretation(item.interpretation)
                ? TrendPointStatus.high
                : TrendPointStatus.normal,
          ),
        );
      }
    } else if (kind == TrendMetricKind.numeric) {
      final anchorCustomUnit = aligned?.unit;
      final scopedItems = def == null && anchorCustomUnit != null
          ? normalizedItems
                .where(
                  (o) => (o.normalizedUnit ?? '').trim() == anchorCustomUnit,
                )
                .toList()
          : normalizedItems;
      final plottable = {...scopedItems, ...rangeItems};
      final candidates = sorted.where(plottable.contains).toList();
      final recent = candidates.length > 12
          ? candidates.sublist(candidates.length - 12)
          : candidates;
      for (var i = 0; i < recent.length; i++) {
        final item = recent[i];
        if (isCountRange(item)) {
          sparkPoints.add(
            TrendSparkPoint(
              x: item.observation.effectiveDateTime.millisecondsSinceEpoch
                  .toDouble(),
              value: statusReadings[item]!.midpoint!,
              status: TrendPointStatus.noRange,
            ),
          );
          continue;
        }
        final formatted = formatter.formatIndexedObservation(
          item,
          preferences: preferences,
        );
        if (formatted.displayValue == null) continue;
        sparkPoints.add(
          TrendSparkPoint(
            x: item.observation.effectiveDateTime.millisecondsSinceEpoch
                .toDouble(),
            value: formatted.displayValue!,
            refLow: formatted.displayRefLow,
            refHigh: formatted.displayRefHigh,
            status: _resolvePointStatus(
              interpretation: item.interpretation,
              refLow: formatted.displayRefLow,
              refHigh: formatted.displayRefHigh,
              value: formatted.displayValue!,
            ),
          ),
        );
      }
    }

    final qualChips = <TrendQualitativeChip>[];
    if (kind == TrendMetricKind.qualitative) {
      final recentQual = qualitativeItems.length > 6
          ? qualitativeItems.sublist(qualitativeItems.length - 6)
          : qualitativeItems;
      for (final item in recentQual) {
        final rawText = item.observation.valueString?.trim();
        qualChips.add(
          TrendQualitativeChip(
            label: (rawText != null && rawText.isNotEmpty) ? rawText : '—',
            date: item.observation.effectiveDateTime,
            isFlagged: _isAbnormalInterpretation(item.interpretation),
          ),
        );
      }
    }

    return TrendMetricCardData(
      canonicalCode: canonicalCode,
      displayName: displayName,
      panelName: panelName,
      kind: kind,
      formattedLatestValue: latestFormatted.formattedValue,
      latestUnit: latestFormatted.displayUnit,
      latestInterpretation: headline.interpretation,
      latestDate: headline.observation.effectiveDateTime,
      readingCount: sorted.length,
      isFlagged: _isAbnormalInterpretation(headline.interpretation),
      isSingleReading: sorted.length == 1,
      sparkPoints: List<TrendSparkPoint>.unmodifiable(sparkPoints),
      qualitativeChips: List<TrendQualitativeChip>.unmodifiable(qualChips),
      gradeLabels: gradeLabels,
    );
  }

  static TrendPointStatus _resolvePointStatus({
    required ObservationInterpretation? interpretation,
    required double? refLow,
    required double? refHigh,
    required double value,
  }) {
    if (interpretation == ObservationInterpretation.criticalHigh) {
      return TrendPointStatus.criticalHigh;
    }
    if (interpretation == ObservationInterpretation.criticalLow) {
      return TrendPointStatus.criticalLow;
    }
    if (interpretation == ObservationInterpretation.high) {
      return TrendPointStatus.high;
    }
    if (interpretation == ObservationInterpretation.low) {
      return TrendPointStatus.low;
    }
    if (interpretation == ObservationInterpretation.normal) {
      return TrendPointStatus.normal;
    }
    if (refLow == null && refHigh == null) {
      return TrendPointStatus.noRange;
    }
    if (refLow != null && value < refLow) return TrendPointStatus.low;
    if (refHigh != null && value > refHigh) return TrendPointStatus.high;
    return TrendPointStatus.normal;
  }

  static bool _isAbnormalInterpretation(
    ObservationInterpretation? interpretation,
  ) {
    return switch (interpretation) {
      ObservationInterpretation.high ||
      ObservationInterpretation.low ||
      ObservationInterpretation.criticalHigh ||
      ObservationInterpretation.criticalLow ||
      ObservationInterpretation.abnormal => true,
      ObservationInterpretation.normal ||
      ObservationInterpretation.unknown ||
      null => false,
    };
  }

  String _formatRawValueWithUnit(double value, String unit) {
    final numText = formatter.formatNumber(value);
    return unit.isEmpty ? numText : '$numText $unit';
  }

  String? _formatLabReportedRange(FhirObservation obs, String canonicalCode) {
    if (obs.referenceRange.isEmpty) return null;
    final primary = obs.referenceRange.first;
    final rawText = primary.text?.trim();
    if (primary.low == null && primary.high == null) {
      return rawText != null && rawText.isNotEmpty ? rawText : null;
    }
    final origUnit =
        (primary.low?.unit.trim().isNotEmpty == true
                ? primary.low!.unit
                : primary.high?.unit)
            ?.trim() ??
        obs.valueQuantity?.unit.trim() ??
        '';
    return formatter.formatRange(
      low: primary.low?.value,
      high: primary.high?.value,
      unit: origUnit,
      canonicalCode: canonicalCode,
      fallbackRawText: rawText,
    );
  }

  static DateTime? _cutoffForRange(TrendTimeRange range, DateTime nowUtc) {
    return switch (range) {
      TrendTimeRange.sixMonths => DateTime.utc(
        nowUtc.year,
        nowUtc.month - 6,
        nowUtc.day,
      ),
      TrendTimeRange.oneYear => DateTime.utc(
        nowUtc.year - 1,
        nowUtc.month,
        nowUtc.day,
      ),
      TrendTimeRange.twoYears => DateTime.utc(
        nowUtc.year - 2,
        nowUtc.month,
        nowUtc.day,
      ),
      TrendTimeRange.all => null,
    };
  }

  static ({
    double minX,
    double maxX,
    double minY,
    double maxY,
    double yInterval,
    List<ReferenceBandSegment> bandSegments,
  })
  _computeChartGeometry(List<TrendDataPoint> points) {
    if (points.isEmpty) {
      return (
        minX: 0,
        maxX: 1,
        minY: 0,
        maxY: 1,
        yInterval: 1,
        bandSegments: const <ReferenceBandSegment>[],
      );
    }

    const ninetyDaysMs = 90 * 86400000.0;
    const oneDayMs = 86400000.0;

    double minX;
    double maxX;
    if (points.length == 1) {
      minX = points.first.x - ninetyDaysMs;
      maxX = points.first.x + ninetyDaysMs;
    } else {
      final firstX = points.first.x;
      final lastX = points.last.x;
      final span = lastX - firstX;
      if (span < oneDayMs) {
        final mid = (firstX + lastX) / 2.0;
        minX = mid - oneDayMs;
        maxX = mid + oneDayMs;
      } else {
        final pad = span * 0.03;
        minX = firstX - pad;
        maxX = lastX + pad;
      }
    }

    final yValues = <double>[];
    for (final p in points) {
      yValues.add(p.value);
      if (p.refLow != null) yValues.add(p.refLow!);
      if (p.refHigh != null) yValues.add(p.refHigh!);
    }
    var rawMin = yValues.reduce(math.min);
    var rawMax = yValues.reduce(math.max);
    final rawSpan = rawMax - rawMin;
    final yPad = rawSpan > 0
        ? rawSpan * 0.15
        : math.max(rawMax.abs() * 0.15, 1.0);
    rawMin -= yPad;
    rawMax += yPad;
    if (yValues.every((v) => v >= 0) && rawMin < 0) {
      rawMin = 0;
    }

    final yScale = _niceAxisBounds(rawMin, rawMax, targetTicks: 4);

    final segments = <ReferenceBandSegment>[];
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final xStart = i == 0 ? minX : (points[i - 1].x + p.x) / 2.0;
      final xEnd = i == points.length - 1
          ? maxX
          : (p.x + points[i + 1].x) / 2.0;
      if (p.refLow == null && p.refHigh == null) {
        segments.add(
          ReferenceBandSegment(
            xStart: xStart,
            xEnd: xEnd,
            hasLow: false,
            hasHigh: false,
          ),
        );
      } else {
        segments.add(
          ReferenceBandSegment(
            xStart: xStart,
            xEnd: xEnd,
            low: p.refLow ?? yScale.minY,
            high: p.refHigh ?? yScale.maxY,
            hasLow: p.refLow != null,
            hasHigh: p.refHigh != null,
          ),
        );
      }
    }

    return (
      minX: minX,
      maxX: maxX,
      minY: yScale.minY,
      maxY: yScale.maxY,
      yInterval: yScale.interval,
      bandSegments: List<ReferenceBandSegment>.unmodifiable(segments),
    );
  }

  static ({double minY, double maxY, double interval}) _niceAxisBounds(
    double rawMin,
    double rawMax, {
    int targetTicks = 4,
  }) {
    final span = math.max(rawMax - rawMin, 1e-6);
    final roughStep = span / targetTicks;
    final mag = math
        .pow(10, (math.log(roughStep) / math.ln10).floor())
        .toDouble();
    const candidates = [1.0, 2.0, 2.5, 5.0, 10.0];
    var step = candidates.last * mag;
    for (final m in candidates) {
      final s = m * mag;
      if (s >= roughStep) {
        step = s;
        break;
      }
    }
    final minY = (rawMin / step).floorToDouble() * step;
    final maxY = (rawMax / step).ceilToDouble() * step;
    return (minY: minY, maxY: maxY, interval: step);
  }

  static int _comparePanelNames(String a, String b) =>
      compareClinicalPanelNames(a, b);
}
