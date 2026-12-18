import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/features/insights/domain/health_insight_models.dart';

DateTime localDay(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

int daysBetween(DateTime earlier, DateTime later) {
  final a = DateTime.utc(earlier.year, earlier.month, earlier.day);
  final b = DateTime.utc(later.year, later.month, later.day);
  return b.difference(a).inDays;
}

/// The numeric value of a reading in its canonical unit, or null when the
/// observation carries no number.
double? readingValue(IndexedObservation item) =>
    item.normalizedValue ?? item.observation.valueQuantity?.value;

DateTime readingTime(IndexedObservation item) =>
    item.observation.effectiveDateTime.toLocal();

/// Readings that came from a health platform, device or manual entry, never
/// from a lab report or a FHIR import. Metric ids resolve to canonical codes
/// through the registry.
class HomeReadings {
  HomeReadings._(this._byCode, this._registry);

  factory HomeReadings.from(
    List<IndexedObservation> all, {
    HealthDataTypeRegistry? registry,
  }) {
    final byCode = <String, List<IndexedObservation>>{};
    for (final item in all) {
      if (!isHomeSource(item.observation.provenance.sourceType)) continue;
      if (readingValue(item) == null) continue;
      byCode.putIfAbsent(item.canonicalCode, () => []).add(item);
    }
    for (final list in byCode.values) {
      list.sort((a, b) => readingTime(a).compareTo(readingTime(b)));
    }
    return HomeReadings._(
      byCode,
      registry ?? HealthDataTypeRegistry.standard(),
    );
  }

  static bool isHomeSource(RecordSourceType type) =>
      type != RecordSourceType.labPdf && type != RecordSourceType.fhirImport;

  final Map<String, List<IndexedObservation>> _byCode;
  final HealthDataTypeRegistry _registry;

  List<IndexedObservation> _all(String registryId) {
    final type = _registry.byId(registryId);
    if (type == null) return const [];
    return _byCode[type.loincCode] ?? const [];
  }

  /// Readings of [registryId] timed in [from] (inclusive) to [to]
  /// (exclusive), oldest first.
  List<IndexedObservation> forMetric(
    String registryId, {
    required DateTime from,
    required DateTime to,
  }) {
    return [
      for (final item in _all(registryId))
        if (!readingTime(item).isBefore(from) && readingTime(item).isBefore(to))
          item,
    ];
  }

  /// Readings of [registryId] over all time, oldest first.
  List<IndexedObservation> allForMetric(String registryId) =>
      List.unmodifiable(_all(registryId));

  List<TimeRange> _mergedAll(String registryId) {
    final ranges = <TimeRange>[];
    for (final item in _all(registryId)) {
      final start = readingTime(item);
      final minutes = readingValue(item)!;
      if (minutes <= 0) continue;
      ranges.add(
        TimeRange(
          start: start,
          end: start.add(Duration(seconds: (minutes * 60).round())),
        ),
      );
    }
    ranges.sort((a, b) => a.start.compareTo(b.start));
    final merged = <TimeRange>[];
    for (final range in ranges) {
      if (merged.isNotEmpty && !range.start.isAfter(merged.last.end)) {
        final last = merged.removeLast();
        merged.add(
          TimeRange(
            start: last.start,
            end: range.end.isAfter(last.end) ? range.end : last.end,
          ),
        );
      } else {
        merged.add(range);
      }
    }
    return merged;
  }

  /// Sessions stored as a start time and a length in minutes, merged so two
  /// apps recording the same night count once. A merged session belongs to
  /// the window when it ends in [from] (inclusive) to [to] (exclusive).
  List<TimeRange> mergedSessions(
    String registryId, {
    required DateTime from,
    required DateTime to,
  }) {
    return [
      for (final range in _mergedAll(registryId))
        if (!range.end.isBefore(from) && range.end.isBefore(to)) range,
    ];
  }

  /// Minutes per local day of the end of each session group. Merged sessions
  /// separated by less than [joinGap] form one group, so HealthKit sleep
  /// stages that straddle midnight land on the wake-up day. A group counts the
  /// minutes of its sessions, not the gaps between them.
  Map<DateTime, double> sessionMinutesPerDay(
    String registryId, {
    required DateTime from,
    required DateTime to,
    Duration joinGap = Duration.zero,
  }) {
    final groups = <({DateTime end, double minutes})>[];
    for (final range in _mergedAll(registryId)) {
      final minutes = range.duration.inSeconds / 60;
      if (groups.isNotEmpty &&
          range.start.difference(groups.last.end) < joinGap) {
        final last = groups.removeLast();
        groups.add((end: range.end, minutes: last.minutes + minutes));
      } else {
        groups.add((end: range.end, minutes: minutes));
      }
    }
    final perDay = <DateTime, double>{};
    for (final group in groups) {
      if (group.end.isBefore(from) || !group.end.isBefore(to)) continue;
      final day = localDay(group.end);
      perDay[day] = (perDay[day] ?? 0) + group.minutes;
    }
    return perDay;
  }

  /// Local days on which a period began, oldest first, within [withinDays]
  /// calendar days up to and including the day of [before]. A period begins on
  /// a reading that follows at least 3 days without a reading, which serves
  /// Health Connect (one reading per period) and HealthKit (one per flow day).
  List<DateTime> periodStarts({
    required DateTime before,
    required int withinDays,
  }) {
    final days = <DateTime>{
      for (final item in _all('menstrual_period')) localDay(readingTime(item)),
    }.toList()..sort();
    final starts = <DateTime>[];
    DateTime? previous;
    for (final day in days) {
      if (previous == null || daysBetween(previous, day) - 1 >= 3) {
        starts.add(day);
      }
      previous = day;
    }
    final last = localDay(before);
    final first = addDays(last, -withinDays);
    return [
      for (final day in starts)
        if (!day.isBefore(first) && !day.isAfter(last)) day,
    ];
  }
}
