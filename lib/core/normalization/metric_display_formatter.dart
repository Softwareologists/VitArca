import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/normalization/unit_preferences.dart';
import 'package:open_health/core/utils/result.dart';

class FormattedMetricReading extends Equatable {
  const FormattedMetricReading({
    required this.formattedValue,
    required this.formattedValueWithUnit,
    this.displayValue,
    this.displayUnit,
    this.displayRefLow,
    this.displayRefHigh,
    this.wasConverted = false,
    this.reportedDisplay,
    this.isUnconvertible = false,
    this.isQualitative = false,
  });

  final double? displayValue;
  final String? displayUnit;
  final String formattedValue;
  final String formattedValueWithUnit;
  final double? displayRefLow;
  final double? displayRefHigh;
  final bool wasConverted;
  final String? reportedDisplay;
  final bool isUnconvertible;
  final bool isQualitative;

  @override
  List<Object?> get props => [
    displayValue,
    displayUnit,
    formattedValue,
    formattedValueWithUnit,
    displayRefLow,
    displayRefHigh,
    wasConverted,
    reportedDisplay,
    isUnconvertible,
    isQualitative,
  ];
}

class MetricDisplayFormatter {
  const MetricDisplayFormatter(this.normalizer);

  final MetricNormalizer normalizer;

  String resolveTargetUnit({
    required String canonicalCode,
    required UnitPreferences preferences,
    String? fallbackUnit,
  }) {
    final def = normalizer.definitionForCode(canonicalCode);
    if (def != null) {
      return preferences.preferredUnitFor(def);
    }
    return fallbackUnit?.trim() ?? '';
  }

  double? convertFromCanonical({
    required String canonicalCode,
    required double canonicalValue,
    required String targetUnit,
  }) {
    final def = normalizer.definitionForCode(canonicalCode);
    if (def == null) return canonicalValue;
    final res = normalizer.convertValue(
      loincCode: def.loincCode,
      value: canonicalValue,
      fromUnit: def.canonicalUnit,
      toUnit: targetUnit,
    );
    return res is Success<double> ? res.value : null;
  }

  String formatNumber(double value, {String? canonicalCode, String? unit}) {
    final def = canonicalCode != null
        ? normalizer.definitionForCode(canonicalCode)
        : null;
    final canonicalUnit = unit != null && unit.trim().isNotEmpty
        ? UnitNormalizer.canonicalize(unit)
        : null;
    final decimals = canonicalUnit != null
        ? def?.decimalsForUnit(canonicalUnit)
        : null;
    if (decimals != null) {
      if (decimals == 0) {
        return value.round().toString();
      }
      return value.toStringAsFixed(decimals);
    }
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  FormattedMetricReading formatIndexedObservation(
    IndexedObservation item, {
    required UnitPreferences preferences,
    String? unitOverride,
  }) {
    final obs = item.observation;
    final origQty = obs.valueQuantity;

    if (origQty == null ||
        item.normalizationStatus == ValueNormalizationStatus.qualitative) {
      final rawText = obs.valueString?.trim();
      final text = (rawText != null && rawText.isNotEmpty) ? rawText : '—';
      return FormattedMetricReading(
        formattedValue: text,
        formattedValueWithUnit: text,
        isQualitative: true,
      );
    }

    final origValue = item.originalValue ?? origQty.value;
    final rawOrigUnit = (item.originalUnit ?? origQty.unit).trim();

    if (item.normalizationStatus == ValueNormalizationStatus.unconvertible ||
        item.normalizationStatus == ValueNormalizationStatus.missingUnit ||
        item.normalizedValue == null) {
      final formattedVal = formatNumber(origValue);
      final formattedWithUnit = rawOrigUnit.isEmpty
          ? formattedVal
          : '$formattedVal $rawOrigUnit';
      double? refLow;
      double? refHigh;
      if (obs.referenceRange.isNotEmpty) {
        final primary = obs.referenceRange.first;
        final rawCanonical = rawOrigUnit.isEmpty
            ? null
            : UnitNormalizer.canonicalize(rawOrigUnit);
        if (primary.low != null &&
            (primary.low!.unit.trim().isEmpty ||
                (rawCanonical != null &&
                    UnitNormalizer.canonicalize(primary.low!.unit) ==
                        rawCanonical))) {
          refLow = primary.low!.value;
        }
        if (primary.high != null &&
            (primary.high!.unit.trim().isEmpty ||
                (rawCanonical != null &&
                    UnitNormalizer.canonicalize(primary.high!.unit) ==
                        rawCanonical))) {
          refHigh = primary.high!.value;
        }
      }
      return FormattedMetricReading(
        displayValue: origValue,
        displayUnit: rawOrigUnit.isEmpty ? null : rawOrigUnit,
        formattedValue: formattedVal,
        formattedValueWithUnit: formattedWithUnit,
        displayRefLow: refLow,
        displayRefHigh: refHigh,
        isUnconvertible:
            item.normalizationStatus == ValueNormalizationStatus.unconvertible,
      );
    }

    final targetUnit =
        unitOverride ??
        resolveTargetUnit(
          canonicalCode: item.canonicalCode,
          preferences: preferences,
          fallbackUnit: item.normalizedUnit,
        );

    final convertedVal = convertFromCanonical(
      canonicalCode: item.canonicalCode,
      canonicalValue: item.normalizedValue!,
      targetUnit: targetUnit,
    );

    final displayVal = convertedVal ?? item.normalizedValue!;
    final displayUnit = convertedVal != null
        ? targetUnit
        : (item.normalizedUnit ?? rawOrigUnit);

    final displayLow = item.normalizedRefLow != null && convertedVal != null
        ? convertFromCanonical(
            canonicalCode: item.canonicalCode,
            canonicalValue: item.normalizedRefLow!,
            targetUnit: targetUnit,
          )
        : item.normalizedRefLow;
    final displayHigh = item.normalizedRefHigh != null && convertedVal != null
        ? convertFromCanonical(
            canonicalCode: item.canonicalCode,
            canonicalValue: item.normalizedRefHigh!,
            targetUnit: targetUnit,
          )
        : item.normalizedRefHigh;

    final formattedVal = formatNumber(
      displayVal,
      canonicalCode: item.canonicalCode,
      unit: displayUnit,
    );
    final formattedWithUnit = displayUnit.isEmpty
        ? formattedVal
        : '$formattedVal $displayUnit';

    final canonicalOrigUnit = rawOrigUnit.isEmpty
        ? ''
        : UnitNormalizer.canonicalize(rawOrigUnit);
    final canonicalDisplayUnit = displayUnit.isEmpty
        ? ''
        : UnitNormalizer.canonicalize(displayUnit);
    final wasConverted =
        canonicalOrigUnit.isNotEmpty &&
        canonicalDisplayUnit.isNotEmpty &&
        canonicalOrigUnit != canonicalDisplayUnit;

    final reportedDisplay = rawOrigUnit.isEmpty
        ? formatNumber(origValue)
        : '${formatNumber(origValue, canonicalCode: item.canonicalCode, unit: rawOrigUnit)} $rawOrigUnit';

    return FormattedMetricReading(
      displayValue: displayVal,
      displayUnit: displayUnit.isEmpty ? null : displayUnit,
      formattedValue: formattedVal,
      formattedValueWithUnit: formattedWithUnit,
      displayRefLow: displayLow,
      displayRefHigh: displayHigh,
      wasConverted: wasConverted,
      reportedDisplay: reportedDisplay,
    );
  }

  FormattedMetricReading formatMetricOverview(
    ProfileMetricOverview overview, {
    required UnitPreferences preferences,
    String? unitOverride,
  }) {
    if (overview.latestNormalizationStatus ==
            ValueNormalizationStatus.qualitative ||
        (overview.latestValue == null &&
            overview.latestOriginalValue == null)) {
      final rawText = overview.latestValueText?.trim();
      final text = (rawText != null && rawText.isNotEmpty) ? rawText : '—';
      return FormattedMetricReading(
        formattedValue: text,
        formattedValueWithUnit: text,
        isQualitative: true,
      );
    }

    if (overview.latestNormalizationStatus ==
            ValueNormalizationStatus.unconvertible ||
        overview.latestNormalizationStatus ==
            ValueNormalizationStatus.missingUnit ||
        overview.latestValue == null) {
      final rawVal = overview.latestOriginalValue!;
      final rawUnit = (overview.latestOriginalUnit ?? '').trim();
      final formattedVal = formatNumber(rawVal);
      return FormattedMetricReading(
        displayValue: rawVal,
        displayUnit: rawUnit.isEmpty ? null : rawUnit,
        formattedValue: formattedVal,
        formattedValueWithUnit: rawUnit.isEmpty
            ? formattedVal
            : '$formattedVal $rawUnit',
        isUnconvertible:
            overview.latestNormalizationStatus ==
            ValueNormalizationStatus.unconvertible,
      );
    }

    final targetUnit =
        unitOverride ??
        resolveTargetUnit(
          canonicalCode: overview.canonicalCode,
          preferences: preferences,
          fallbackUnit: overview.unit,
        );
    final convertedVal = convertFromCanonical(
      canonicalCode: overview.canonicalCode,
      canonicalValue: overview.latestValue!,
      targetUnit: targetUnit,
    );
    final displayVal = convertedVal ?? overview.latestValue!;
    final displayUnit = convertedVal != null
        ? targetUnit
        : (overview.unit ?? '');
    final formattedVal = formatNumber(
      displayVal,
      canonicalCode: overview.canonicalCode,
      unit: displayUnit,
    );
    final formattedWithUnit = displayUnit.isEmpty
        ? formattedVal
        : '$formattedVal $displayUnit';

    final rawOrigUnit = (overview.latestOriginalUnit ?? '').trim();
    final canonicalOrigUnit = rawOrigUnit.isEmpty
        ? ''
        : UnitNormalizer.canonicalize(rawOrigUnit);
    final canonicalDisplayUnit = displayUnit.isEmpty
        ? ''
        : UnitNormalizer.canonicalize(displayUnit);
    final wasConverted =
        canonicalOrigUnit.isNotEmpty &&
        canonicalDisplayUnit.isNotEmpty &&
        canonicalOrigUnit != canonicalDisplayUnit;

    return FormattedMetricReading(
      displayValue: displayVal,
      displayUnit: displayUnit.isEmpty ? null : displayUnit,
      formattedValue: formattedVal,
      formattedValueWithUnit: formattedWithUnit,
      wasConverted: wasConverted,
      reportedDisplay: overview.latestOriginalValue != null
          ? (rawOrigUnit.isEmpty
                ? formatNumber(overview.latestOriginalValue!)
                : '${formatNumber(overview.latestOriginalValue!, canonicalCode: overview.canonicalCode, unit: rawOrigUnit)} $rawOrigUnit')
          : null,
    );
  }

  String formatRange({
    double? low,
    double? high,
    required String unit,
    String? canonicalCode,
    String? fallbackRawText,
  }) {
    if (low == null && high == null) {
      return fallbackRawText?.trim() ?? '';
    }
    final suffix = unit.isEmpty ? '' : ' $unit';
    if (low != null && high != null) {
      return '${formatNumber(low, canonicalCode: canonicalCode, unit: unit)} - '
          '${formatNumber(high, canonicalCode: canonicalCode, unit: unit)}$suffix';
    }
    if (high != null) {
      return '≤ ${formatNumber(high, canonicalCode: canonicalCode, unit: unit)}$suffix';
    }
    return '≥ ${formatNumber(low!, canonicalCode: canonicalCode, unit: unit)}$suffix';
  }
}
