import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/normalization/clinical_panel_order.dart';
import 'package:vitarca/core/normalization/custom_unit_alignment.dart';
import 'package:vitarca/core/normalization/metric_catalog.dart';
import 'package:vitarca/core/normalization/metric_display_formatter.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/specimen_tag_policy.dart';
import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/utils/date_formatters.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_models.dart';
import 'package:vitarca/features/profiles/domain/profile_models.dart';

class UnifiedReportAggregator {
  UnifiedReportAggregator({
    required this.recordRepository,
    required this.profileRepository,
    required this.metricNormalizer,
    required this.formatter,
    this.knowledgeBase,
    DateTime Function()? nowProvider,
  }) : _nowProvider = nowProvider ?? DateTime.now;

  final FhirRecordRepository recordRepository;
  final ProfileRepository profileRepository;
  final MetricNormalizer metricNormalizer;
  final MetricDisplayFormatter formatter;
  final LoincKnowledgeBase? knowledgeBase;

  SpecimenTagPolicy _tagPolicy(List<IndexedObservation> observations) =>
      SpecimenTagPolicy(
        observed: [
          for (final obs in observations)
            (obs.canonicalDisplayName, obs.specimen),
        ],
        knowledgeBase: knowledgeBase,
      );

  String _panelName(
    String code,
    MetricDefinition? def,
    IndexedObservation obs,
  ) => resolvePanelName(
    definition: def,
    sectionPanel: obs.sectionPanel,
    loincClass: knowledgeBase?.byCode(code)?.loincClass,
  );
  final DateTime Function() _nowProvider;

  Future<Result<PdfReportAvailableFilters>> loadAvailableFilters(
    String profileId,
  ) async {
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

    final sourceTypes = <RecordSourceType>{};
    final byCode = <String, List<IndexedObservation>>{};
    for (final item in observations) {
      sourceTypes.add(item.observation.provenance.sourceType);
      byCode
          .putIfAbsent(item.canonicalCode, () => <IndexedObservation>[])
          .add(item);
    }

    final tagPolicy = _tagPolicy(observations);
    final options = <PdfReportMetricOption>[];
    for (final entry in byCode.entries) {
      final def = metricNormalizer.definitionForCode(entry.key);
      final first = entry.value.first;
      final name = tagPolicy.label(
        def?.canonicalName ?? first.canonicalDisplayName,
        first.specimen,
      );
      final panel = _panelName(entry.key, def, first);
      options.add(
        PdfReportMetricOption(
          canonicalCode: entry.key,
          displayName: name,
          panelName: panel,
          readingCount: entry.value.length,
        ),
      );
    }
    options.sort((a, b) {
      final panelCmp = _comparePanelNames(a.panelName, b.panelName);
      if (panelCmp != 0) return panelCmp;
      return a.displayName.compareTo(b.displayName);
    });

    return Success(
      PdfReportAvailableFilters(
        sourceTypes: Set<RecordSourceType>.unmodifiable(sourceTypes),
        metrics: List<PdfReportMetricOption>.unmodifiable(options),
      ),
    );
  }

  Future<Result<UnifiedReportData>> aggregate({
    required PdfReportFilter filter,
    required UnitPreferences preferences,
  }) async {
    final profileResult = await profileRepository.getProfileSummary(
      filter.profileId,
    );
    if (profileResult is Failure<ProfileSummary?>) {
      return Failure(profileResult.error);
    }
    final profile = (profileResult as Success<ProfileSummary?>).value;
    if (profile == null) {
      return Failure(
        ValidationFailure('Profile ${filter.profileId} was not found.'),
      );
    }

    final obsResult = await recordRepository.listObservationsForProfile(
      filter.profileId,
    );
    if (obsResult is Failure<List<IndexedObservation>>) {
      return Failure(obsResult.error);
    }
    final allObs = [
      for (final obs in (obsResult as Success<List<IndexedObservation>>).value)
        if (!nonTrendMetricCodes.contains(obs.canonicalCode)) obs,
    ];

    final nowUtc = _nowProvider().toUtc();
    final bounds = _resolveDateBounds(filter, nowUtc);

    final filtered = <IndexedObservation>[];
    for (final item in allObs) {
      final obs = item.observation;
      final dt = obs.effectiveDateTime.toUtc();
      if (bounds.start != null && dt.isBefore(bounds.start!)) {
        continue;
      }
      if (bounds.end != null && dt.isAfter(bounds.end!)) {
        continue;
      }
      if (filter.includedSourceTypes.isNotEmpty &&
          !filter.includedSourceTypes.contains(obs.provenance.sourceType)) {
        continue;
      }
      if (filter.includedCanonicalCodes.isNotEmpty &&
          !filter.includedCanonicalCodes.contains(item.canonicalCode)) {
        continue;
      }
      filtered.add(item);
    }

    final grouped = <String, List<IndexedObservation>>{};
    for (final item in filtered) {
      grouped
          .putIfAbsent(item.canonicalCode, () => <IndexedObservation>[])
          .add(item);
    }

    final sections = <PdfReportMetricSection>[];
    final sourceAccum =
        <
          (RecordSourceType, String),
          ({int count, DateTime minDate, DateTime maxDate})
        >{};

    final tagPolicy = _tagPolicy(allObs);
    for (final entry in grouped.entries) {
      final section = _buildMetricSection(
        canonicalCode: entry.key,
        items: entry.value,
        preferences: preferences,
        tagPolicy: tagPolicy,
      );
      if (section == null) continue;
      if (filter.includeOutOfRangeOnly) {
        final hasFlag = filter.mode == PdfReportMode.latestSnapshot
            ? section.latestPoint.isAbnormal
            : (section.latestPoint.isAbnormal ||
                  section.stats.abnormalCount > 0);
        if (!hasFlag) continue;
      }
      sections.add(section);

      final pointsForProvenance = filter.mode == PdfReportMode.latestSnapshot
          ? [section.latestPoint]
          : section.points;
      for (final point in pointsForProvenance) {
        final key = (point.sourceType, point.sourceName);
        final prev = sourceAccum[key];
        final dt = point.date.toUtc();
        if (prev == null) {
          sourceAccum[key] = (count: 1, minDate: dt, maxDate: dt);
        } else {
          sourceAccum[key] = (
            count: prev.count + 1,
            minDate: dt.isBefore(prev.minDate) ? dt : prev.minDate,
            maxDate: dt.isAfter(prev.maxDate) ? dt : prev.maxDate,
          );
        }
      }
    }

    final byPanel = <String, List<PdfReportMetricSection>>{};
    for (final section in sections) {
      byPanel
          .putIfAbsent(section.panelName, () => <PdfReportMetricSection>[])
          .add(section);
    }

    final panelNames = byPanel.keys.toList()..sort(_comparePanelNames);
    final panels = <PdfReportPanelGroup>[];
    for (final panelName in panelNames) {
      final panelMetrics = byPanel[panelName]!
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
      panels.add(
        PdfReportPanelGroup(
          panelName: panelName,
          metrics: List<PdfReportMetricSection>.unmodifiable(panelMetrics),
        ),
      );
    }

    final sources =
        <PdfReportSourceSummary>[
          for (final entry in sourceAccum.entries)
            PdfReportSourceSummary(
              sourceType: entry.key.$1,
              sourceName: entry.key.$2,
              readingCount: entry.value.count,
              earliestDate: entry.value.minDate,
              latestDate: entry.value.maxDate,
            ),
        ]..sort((a, b) {
          final countCmp = b.readingCount.compareTo(a.readingCount);
          if (countCmp != 0) return countCmp;
          return a.sourceName.compareTo(b.sourceName);
        });

    final flaggedCount = sections.where((s) => s.latestPoint.isAbnormal).length;
    final totalReadings = filter.mode == PdfReportMode.latestSnapshot
        ? sections.length
        : sections.fold<int>(0, (sum, s) => sum + s.points.length);
    final totalFlaggedReadings = filter.mode == PdfReportMode.latestSnapshot
        ? flaggedCount
        : sections.fold<int>(0, (sum, s) => sum + s.stats.abnormalCount);

    return Success(
      UnifiedReportData(
        profileId: profile.id,
        profileName: profile.displayName,
        profileBirthDate: profile.birthDate,
        profileGender: profile.gender?.label,
        mode: filter.mode,
        generatedAt: nowUtc,
        rangeStart: bounds.start,
        rangeEnd: bounds.end,
        dateRangeLabel: bounds.label,
        unitSystemLabel: preferences.defaultSystem == UnitSystem.si
            ? 'SI (Metric)'
            : 'Conventional (US)',
        panels: List<PdfReportPanelGroup>.unmodifiable(panels),
        sources: List<PdfReportSourceSummary>.unmodifiable(sources),
        totalMetricCount: sections.length,
        flaggedMetricCount: flaggedCount,
        totalReadingCount: totalReadings,
        totalFlaggedReadingCount: totalFlaggedReadings,
      ),
    );
  }

  PdfReportMetricSection? _buildMetricSection({
    required String canonicalCode,
    required List<IndexedObservation> items,
    required UnitPreferences preferences,
    required SpecimenTagPolicy tagPolicy,
  }) {
    if (items.isEmpty) return null;
    final sorted = List<IndexedObservation>.from(items)
      ..sort(
        (a, b) => a.observation.effectiveDateTime.compareTo(
          b.observation.effectiveDateTime,
        ),
      );

    final def = metricNormalizer.definitionForCode(canonicalCode);
    final latest = sorted.last;
    final displayName = tagPolicy.label(
      def?.canonicalName ?? latest.canonicalDisplayName,
      latest.specimen,
    );
    final panelName = _panelName(canonicalCode, def, latest);

    String? anchorCustomUnit;
    var seriesItems = sorted;
    if (def == null) {
      final aligned = alignCustomUnits(sorted, metricNormalizer);
      anchorCustomUnit = aligned.unit;
      seriesItems = aligned.items;
    }

    final canonicalAnchorCustomUnit = anchorCustomUnit != null
        ? UnitNormalizer.canonicalize(anchorCustomUnit)
        : null;

    final targetUnit = def != null
        ? formatter.resolveTargetUnit(
            canonicalCode: canonicalCode,
            preferences: preferences,
          )
        : (anchorCustomUnit ??
              sorted.last.normalizedUnit ??
              sorted.last.originalUnit ??
              '');

    final points = <PdfReportPoint>[];
    final numericValues = <double>[];
    final distinctOriginalUnits = <String>{};
    var abnormalCount = 0;
    var hasMixedConverted = false;

    for (final item in seriesItems) {
      final obs = item.observation;
      final formatted = formatter.formatIndexedObservation(
        item,
        preferences: preferences,
        unitOverride: targetUnit.isEmpty ? null : targetUnit,
      );

      final isQual =
          formatted.isQualitative ||
          obs.valueQuantity == null ||
          item.normalizationStatus == ValueNormalizationStatus.qualitative;

      final origUnit = (item.originalUnit ?? obs.valueQuantity?.unit ?? '')
          .trim();
      if (!isQual && origUnit.isNotEmpty) {
        distinctOriginalUnits.add(UnitNormalizer.canonicalize(origUnit));
      }

      if (formatted.wasConverted) {
        hasMixedConverted = true;
      }

      final displayUnit = formatted.displayUnit ?? targetUnit;
      final rangeLabel = _resolveRangeLabel(
        obs: obs,
        formatted: formatted,
        canonicalCode: canonicalCode,
        displayUnit: displayUnit,
      );

      final isAbnormal = _isReadingAbnormal(
        interpretation: item.interpretation,
        value: formatted.displayValue,
        refLow: formatted.displayRefLow,
        refHigh: formatted.displayRefHigh,
      );
      if (isAbnormal) {
        abnormalCount += 1;
      }

      final canonicalItemUnit = UnitNormalizer.canonicalize(
        (item.normalizedUnit ?? '').trim(),
      );
      final customUnitMatches =
          def != null ||
          (canonicalAnchorCustomUnit != null &&
              canonicalItemUnit == canonicalAnchorCustomUnit);

      final includeAsNormalizedNumeric =
          !isQual &&
          item.normalizationStatus == ValueNormalizationStatus.normalized &&
          item.normalizedValue != null &&
          !formatted.isUnconvertible &&
          formatted.displayValue != null &&
          customUnitMatches;

      if (includeAsNormalizedNumeric) {
        numericValues.add(formatted.displayValue!);
      }

      points.add(
        PdfReportPoint(
          observationId: obs.id,
          date: obs.effectiveDateTime.toUtc(),
          numericValue: includeAsNormalizedNumeric
              ? formatted.displayValue
              : null,
          formattedValue: formatted.formattedValue,
          unit: isQual ? null : displayUnit,
          refLow: includeAsNormalizedNumeric ? formatted.displayRefLow : null,
          refHigh: includeAsNormalizedNumeric ? formatted.displayRefHigh : null,
          rangeLabel: rangeLabel,
          interpretation: item.interpretation,
          isAbnormal: isAbnormal,
          sourceType: obs.provenance.sourceType,
          sourceName: obs.provenance.sourceName,
          wasConverted: formatted.wasConverted,
          reportedDisplay: formatted.reportedDisplay,
        ),
      );
    }

    final isQualitativeOnly = numericValues.isEmpty;
    final hasMixedUnitSources =
        hasMixedConverted || distinctOriginalUnits.length > 1;

    double? minVal;
    double? maxVal;
    double? avgVal;
    double? latestVal;
    double? deltaVal;
    if (numericValues.isNotEmpty) {
      var curMin = numericValues.first;
      var curMax = numericValues.first;
      var sum = 0.0;
      for (final v in numericValues) {
        if (v < curMin) curMin = v;
        if (v > curMax) curMax = v;
        sum += v;
      }
      minVal = curMin;
      maxVal = curMax;
      avgVal = sum / numericValues.length;
      if (numericValues.length >= 2) {
        deltaVal = numericValues.last - numericValues[numericValues.length - 2];
      }
    }
    latestVal = points.last.numericValue;

    String fmtNum(double val) => formatter.formatNumber(
      val,
      canonicalCode: canonicalCode,
      unit: targetUnit,
    );

    String? formattedDelta;
    if (deltaVal != null) {
      final sign = deltaVal > 0 ? '+' : (deltaVal < 0 ? '-' : '');
      formattedDelta = '$sign${fmtNum(deltaVal.abs())}';
    }

    return PdfReportMetricSection(
      canonicalCode: canonicalCode,
      displayName: displayName,
      panelName: panelName,
      unit: targetUnit,
      isQualitativeOnly: isQualitativeOnly,
      hasMixedUnitSources: hasMixedUnitSources,
      points: List<PdfReportPoint>.unmodifiable(points),
      latestPoint: points.last,
      stats: PdfReportMetricStats(
        readingCount: points.length,
        abnormalCount: abnormalCount,
        min: minVal,
        max: maxVal,
        average: avgVal,
        latest: latestVal,
        deltaFromPrevious: deltaVal,
        formattedMin: minVal != null ? fmtNum(minVal) : null,
        formattedMax: maxVal != null ? fmtNum(maxVal) : null,
        formattedAverage: avgVal != null ? fmtNum(avgVal) : null,
        formattedLatest: latestVal != null
            ? fmtNum(latestVal)
            : points.last.formattedValue,
        formattedDelta: formattedDelta,
      ),
    );
  }

  String? _resolveRangeLabel({
    required FhirObservation obs,
    required FormattedMetricReading formatted,
    required String canonicalCode,
    required String displayUnit,
  }) {
    if (formatted.displayRefLow != null || formatted.displayRefHigh != null) {
      return formatter.formatRange(
        low: formatted.displayRefLow,
        high: formatted.displayRefHigh,
        unit: displayUnit,
        canonicalCode: canonicalCode,
      );
    }
    if (obs.referenceRange.isNotEmpty) {
      final raw = obs.referenceRange.first.text?.trim();
      if (raw != null && raw.isNotEmpty) return raw;
    }
    return null;
  }

  static bool _isReadingAbnormal({
    required ObservationInterpretation? interpretation,
    required double? value,
    required double? refLow,
    required double? refHigh,
  }) {
    switch (interpretation) {
      case ObservationInterpretation.high:
      case ObservationInterpretation.low:
      case ObservationInterpretation.criticalHigh:
      case ObservationInterpretation.criticalLow:
      case ObservationInterpretation.abnormal:
        return true;
      case ObservationInterpretation.normal:
        return false;
      case ObservationInterpretation.unknown:
      case null:
        if (value == null) return false;
        if (refLow != null && value < refLow) return true;
        if (refHigh != null && value > refHigh) return true;
        return false;
    }
  }

  static ({DateTime? start, DateTime? end, String label}) _resolveDateBounds(
    PdfReportFilter filter,
    DateTime nowUtc,
  ) {
    switch (filter.dateRange) {
      case PdfReportDateRange.last30Days:
        final start = nowUtc.subtract(const Duration(days: 30));
        return (start: start, end: nowUtc, label: 'Last 30 Days');
      case PdfReportDateRange.last90Days:
        final start = nowUtc.subtract(const Duration(days: 90));
        return (start: start, end: nowUtc, label: 'Last 90 Days');
      case PdfReportDateRange.last12Months:
        final start = DateTime.utc(nowUtc.year - 1, nowUtc.month, nowUtc.day);
        return (start: start, end: nowUtc, label: 'Last 12 Months');
      case PdfReportDateRange.allTime:
        return (start: null, end: null, label: 'All Recorded History');
      case PdfReportDateRange.custom:
        final start = filter.customStart != null
            ? DateTime.utc(
                filter.customStart!.year,
                filter.customStart!.month,
                filter.customStart!.day,
              )
            : null;
        final end = filter.customEnd != null
            ? DateTime.utc(
                filter.customEnd!.year,
                filter.customEnd!.month,
                filter.customEnd!.day,
                23,
                59,
                59,
                999,
              )
            : null;
        final label = start != null && end != null
            ? '${_isoDate(start)} to ${_isoDate(end)}'
            : (start != null
                  ? 'From ${_isoDate(start)}'
                  : (end != null ? 'Until ${_isoDate(end)}' : 'Custom Range'));
        return (start: start, end: end, label: label);
    }
  }

  static String _isoDate(DateTime dt) => formatIsoDate(dt, utc: true);

  static int _comparePanelNames(String a, String b) =>
      compareClinicalPanelNames(a, b);
}
