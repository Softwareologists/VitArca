import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/utils/result.dart';

/// Puts the readings of a test outside the catalog on one unit.
///
/// The trend unit is the unit most readings were reported in; a tie goes to
/// the latest reading's unit. Readings in another unit of the same kind are
/// converted, range bounds included. Readings that cannot be converted are
/// returned unchanged, so callers still list them as unplotted.
({String? unit, List<IndexedObservation> items}) alignCustomUnits(
  List<IndexedObservation> items,
  MetricNormalizer normalizer,
) {
  final counts = <String, int>{};
  String? latestUnit;
  DateTime? latestDate;
  for (final item in items) {
    final unit = _plottableUnit(item);
    if (unit == null) continue;
    counts[unit] = (counts[unit] ?? 0) + 1;
    final date = item.observation.effectiveDateTime;
    if (latestDate == null || !date.isBefore(latestDate)) {
      latestDate = date;
      latestUnit = unit;
    }
  }
  if (counts.isEmpty) return (unit: null, items: items);
  final best = counts.values.reduce((a, b) => a > b ? a : b);
  final anchor = counts[latestUnit] == best
      ? latestUnit!
      : counts.entries.firstWhere((e) => e.value == best).key;

  final aligned = [
    for (final item in items) _convert(item, anchor, normalizer) ?? item,
  ];
  return (unit: anchor, items: aligned);
}

String? _plottableUnit(IndexedObservation item) {
  if (item.normalizationStatus != ValueNormalizationStatus.normalized ||
      item.normalizedValue == null) {
    return null;
  }
  final unit = item.normalizedUnit?.trim();
  return unit == null || unit.isEmpty ? null : unit;
}

IndexedObservation? _convert(
  IndexedObservation item,
  String anchor,
  MetricNormalizer normalizer,
) {
  final unit = _plottableUnit(item);
  if (unit == null || unit == anchor) return null;
  double? convert(double? value) {
    if (value == null) return null;
    final result = normalizer.convertUnits(
      value: value,
      from: unit,
      to: anchor,
    );
    return result is Success<double> ? result.value : null;
  }

  final value = convert(item.normalizedValue);
  if (value == null) return null;
  return IndexedObservation(
    observation: item.observation,
    canonicalCode: item.canonicalCode,
    canonicalDisplayName: item.canonicalDisplayName,
    normalizedValue: value,
    normalizedUnit: anchor,
    originalValue: item.originalValue,
    originalUnit: item.originalUnit,
    normalizationStatus: item.normalizationStatus,
    normalizedRefLow: convert(item.normalizedRefLow),
    normalizedRefHigh: convert(item.normalizedRefHigh),
    interpretation: item.interpretation,
    specimen: item.specimen,
    sectionPanel: item.sectionPanel,
  );
}
