import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/health_sync/health_record_mapper.dart';
import 'package:vitarca/core/normalization/metric_display_formatter.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/insights/domain/health_insight_models.dart';
import 'package:vitarca/features/insights/domain/health_insights_service.dart';
import 'package:vitarca/features/insights/domain/home_readings.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repo;
  late HealthInsightsService service;
  var seq = 0;

  const registryTypes = HealthDataTypeRegistry.standardTypes;
  final registry = HealthDataTypeRegistry.standard();
  const mapper = HealthRecordMapper();
  const labProvenance = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Thyrocare',
  );

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_insights_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'insights.db')),
        passphrase: 'insights-test-key',
        runInBackground: false,
      ),
    );
    final normalizer = MetricNormalizer();
    repo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: normalizer,
    );
    service = HealthInsightsService(
      recordRepository: repo,
      formatter: MetricDisplayFormatter(normalizer),
      preferences: const UnitPreferences(defaultSystem: UnitSystem.si),
    );
    await repo.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Aarav',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'VitArca',
        ),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<void> home(
    String typeId,
    DateTime time,
    double value, {
    HealthPlatform platform = HealthPlatform.healthConnect,
  }) async {
    final type = registryTypes.firstWhere((t) => t.id == typeId);
    await repo.saveStandaloneObservation(
      mapper.toObservation(
        profileId: 'p1',
        platform: platform,
        type: type,
        record: HealthRecord(
          typeId: typeId,
          platformRecordId: 'rec-${seq++}',
          time: time,
          value: value,
          unit: type.unit,
        ),
      ),
    );
  }

  Future<void> lab(String name, DateTime date, double value, String unit) =>
      repo.saveStandaloneObservation(
        FhirObservation(
          id: 'lab-${seq++}',
          patientId: 'p1',
          code: FhirCodeableConcept(text: name),
          effectiveDateTime: date.toUtc(),
          valueQuantity: FhirQuantity(value: value, unit: unit),
          provenance: labProvenance,
        ),
      );

  Future<IndexedObservation> hba1cResult() async {
    final result = await repo.getObservationsByCanonicalCode(
      profileId: 'p1',
      canonicalCode: '4548-4',
    );
    return (result as Success<List<IndexedObservation>>).value.last;
  }

  final draw = DateTime(2026, 11, 10);

  Future<void> homeGlucoseOnDays(int days, double value) async {
    for (var i = 1; i <= days; i++) {
      await home('blood_glucose', DateTime(2026, 11, 10 - i, 8), value);
    }
  }

  Future<List<ContextLine>> around({bool cycleDay = false}) async {
    final result = await service.aroundThisTest(
      profileId: 'p1',
      drawDate: draw,
      includeCycleDay: cycleDay,
    );
    return (result as Success<AroundThisTest>).value.lines;
  }

  test(
    'a profile with lab results only yields no insights and no errors',
    () async {
      await lab('HbA1c', draw, 6.4, '%');
      await lab('Fasting Glucose', draw, 110, 'mg/dL');
      final a1c = await hba1cResult();

      expect(await around(), isEmpty);
      final comparison = await service.hba1cComparison(
        profileId: 'p1',
        hba1c: a1c,
      );
      expect((comparison as Success<HbA1cComparison?>).value, isNull);
      final change = await service.labChangeContext(
        profileId: 'p1',
        canonicalCode: '4548-4',
      );
      expect((change as Success<LabChangeContext?>).value, isNull);
      final visits = await service.betweenVisits(
        profileId: 'p1',
        start: DateTime(2026, 6, 1),
        end: DateTime(2026, 12, 1),
      );
      final between = (visits as Success<BetweenVisits>).value;
      expect(between.metrics, isEmpty);
      expect(between.gaps, isEmpty);
      final overlay = await service.overlayMetricIds(
        profileId: 'p1',
        start: DateTime(2026, 6, 1),
        end: DateTime(2026, 12, 1),
      );
      expect((overlay as Success<List<String>>).value, isEmpty);
    },
  );

  test('around this test grows line by line as data arrives', () async {
    await home('body_weight', DateTime(2026, 11, 7, 7), 70);
    expect((await around()).map((l) => l.metricId), ['body_weight']);

    await home('steps', DateTime(2026, 11, 9, 9), 3000);
    await home('steps', DateTime(2026, 11, 9, 18), 3000);
    await home('steps', DateTime(2026, 11, 8, 12), 8000);
    expect((await around()).map((l) => l.metricId), ['body_weight']);

    await home('steps', DateTime(2026, 11, 5, 12), 10000);
    final lines = await around();
    expect(lines.map((l) => l.metricId), ['body_weight', 'steps']);
    expect(lines.last.formattedValue, '8000 steps');
  });

  test('home glucose excludes lab glucose', () async {
    await homeGlucoseOnDays(14, 112);
    await lab('Fasting Glucose', DateTime(2026, 10, 20), 300, 'mg/dL');
    await lab('HbA1c', draw, 6.4, '%');

    final result = await service.hba1cComparison(
      profileId: 'p1',
      hba1c: await hba1cResult(),
    );
    final comparison = (result as Success<HbA1cComparison?>).value!;
    expect(comparison.homeAverageMgDl, closeTo(112, 0.001));
    expect(comparison.homeDays, 14);
  });

  test('HbA1c 6.4% against home average 112 mg/dL', () async {
    await homeGlucoseOnDays(14, 112);
    await lab('HbA1c', draw, 6.4, '%');

    final result = await service.hba1cComparison(
      profileId: 'p1',
      hba1c: await hba1cResult(),
    );
    final comparison = (result as Success<HbA1cComparison?>).value!;
    expect(comparison.eagMgDl, 137.0);
    expect(comparison.exceedsMargin, isTrue);
  });

  test(
    'HbA1c in mmol/mol converts to one decimal before the formula',
    () async {
      await homeGlucoseOnDays(14, 112);
      await lab('HbA1c', draw, 46, 'mmol/mol');

      final result = await service.hba1cComparison(
        profileId: 'p1',
        hba1c: await hba1cResult(),
      );
      final comparison = (result as Success<HbA1cComparison?>).value!;
      expect(comparison.hba1cPercent, 6.4);
      expect(comparison.eagMgDl, 137.0);
    },
  );

  test('overlapping sleep sessions from two apps count once', () async {
    await home('sleep_duration', DateTime(2026, 11, 9, 23), 480);
    await home('sleep_duration', DateTime(2026, 11, 9, 23, 30), 420);
    final all = (await repo.listObservationsForProfile(
      'p1',
    ) as Success<List<IndexedObservation>>).value;

    final sessions = HomeReadings.from(all, registry: registry).mergedSessions(
      'sleep_duration',
      from: DateTime(2026, 11, 10),
      to: DateTime(2026, 11, 11),
    );

    expect(sessions, hasLength(1));
    expect(sessions.single.duration.inMinutes, 480);
  });

  test('a HealthKit period starts after 3 days without flow', () async {
    for (final day in [
      for (final d in [1, 2, 4, 5]) DateTime(2026, 11, d, 9),
      DateTime(2026, 11, 29, 9),
      DateTime(2026, 11, 30, 9),
      DateTime(2026, 12, 1, 9),
      DateTime(2026, 12, 2, 9),
    ]) {
      await home(
        'menstrual_period',
        day,
        1,
        platform: HealthPlatform.healthKit,
      );
    }
    final all = (await repo.listObservationsForProfile(
      'p1',
    ) as Success<List<IndexedObservation>>).value;

    final starts = HomeReadings.from(
      all,
      registry: registry,
    ).periodStarts(before: DateTime(2026, 12, 3), withinDays: 45);

    expect(starts, [DateTime(2026, 11, 1), DateTime(2026, 11, 29)]);
  });

  test('between visits reports a gap', () async {
    for (final day in [8, 10, 12]) {
      final time = DateTime(2026, 8, day, 9);
      await home('blood_pressure_systolic', time, 120);
      await home('blood_pressure_diastolic', time, 80);
    }
    await home('body_weight', DateTime(2026, 8, 1, 7), 58);
    for (final day in [10, 15, 20]) {
      await home('body_weight', DateTime(2026, 11, day, 7), 60.0 + day - 10);
    }

    final result = await service.betweenVisits(
      profileId: 'p1',
      start: DateTime(2026, 9, 1),
      end: DateTime(2026, 12, 1),
    );
    final visits = (result as Success<BetweenVisits>).value;

    expect(visits.gaps, [
      MetricGap(
        metricId: 'blood_pressure_systolic',
        lastReading: DateTime(2026, 8, 12),
      ),
    ]);
    expect(visits.metrics, [
      const MetricPeriodStats(
        metricId: 'body_weight',
        average: 65,
        min: 60,
        max: 70,
        days: 3,
        unit: 'kg',
      ),
    ]);
  });

  test('HealthKit sleep stages across midnight count as one night on the wake-up day', () async {
    for (final day in [9, 10, 11]) {
      await home(
        'sleep_duration',
        DateTime(2026, 11, day, 22, 30),
        80,
        platform: HealthPlatform.healthKit,
      );
      await home(
        'sleep_duration',
        DateTime(2026, 11, day + 1, 0, 10),
        140,
        platform: HealthPlatform.healthKit,
      );
      await home(
        'sleep_duration',
        DateTime(2026, 11, day + 1, 2, 30),
        240,
        platform: HealthPlatform.healthKit,
      );
    }

    final result = await service.betweenVisits(
      profileId: 'p1',
      start: DateTime(2026, 11, 1),
      end: DateTime(2026, 11, 30),
    );
    final sleep = (result as Success<BetweenVisits>).value.metrics.single;

    expect(sleep.metricId, 'sleep_duration');
    expect(sleep.days, 3);
    expect(sleep.average, 460);
    expect(sleep.min, 460);
  });

  test('a period starts after exactly 3 empty days but not after 2', () async {
    for (final day in [1, 5, 8]) {
      await home(
        'menstrual_period',
        DateTime(2026, 11, day, 9),
        1,
        platform: HealthPlatform.healthKit,
      );
    }
    final all = (await repo.listObservationsForProfile(
      'p1',
    ) as Success<List<IndexedObservation>>).value;

    final starts = HomeReadings.from(
      all,
      registry: registry,
    ).periodStarts(before: DateTime(2026, 11, 20), withinDays: 45);

    expect(starts, [DateTime(2026, 11, 1), DateTime(2026, 11, 5)]);
  });

  test('around this test adds BMI and the cycle day', () async {
    await home('body_weight', DateTime(2026, 11, 8, 7), 70);
    await home('body_height', DateTime(2026, 3, 1, 7), 175);
    await home('menstrual_period', DateTime(2026, 11, 3, 7), 1);

    final lines = await around(cycleDay: true);

    expect(lines.map((l) => l.metricId), [
      'body_weight',
      'bmi',
      'menstrual_period',
    ]);
    expect(lines[1].formattedValue, '22.9 kg/m²');
    expect(lines[2].formattedValue, 'Day 8');
  });

  test(
    'the home glucose minimum is 14 days and a close average is within margin',
    () async {
      await lab('HbA1c', draw, 6.4, '%');
      await homeGlucoseOnDays(13, 137);
      final a1c = await hba1cResult();
      final thirteen = await service.hba1cComparison(
        profileId: 'p1',
        hba1c: a1c,
      );
      expect((thirteen as Success<HbA1cComparison?>).value, isNull);

      await home('blood_glucose', DateTime(2026, 10, 20, 8), 137);
      final fourteen = await service.hba1cComparison(
        profileId: 'p1',
        hba1c: a1c,
      );
      final comparison = (fourteen as Success<HbA1cComparison?>).value!;
      expect(comparison.homeDays, 14);
      expect(comparison.exceedsMargin, isFalse);
    },
  );

  test('lab change context pairs two results with weight and steps, and the overlay lists metrics with readings', () async {
    await lab('HbA1c', DateTime(2026, 6, 10), 6.0, '%');
    await lab('HbA1c', DateTime(2026, 11, 10), 6.4, '%');
    await home('body_weight', DateTime(2026, 6, 9, 7), 70);
    await home('body_weight', DateTime(2026, 11, 9, 7), 72);
    for (final day in [3, 5, 8]) {
      await home('steps', DateTime(2026, 6, day, 12), 4000);
      await home('steps', DateTime(2026, 11, day, 12), 9000);
    }
    await home('heart_rate', DateTime(2027, 1, 5, 12), 70);

    final result = await service.labChangeContext(
      profileId: 'p1',
      canonicalCode: '4548-4',
    );
    final context = (result as Success<LabChangeContext?>).value!;

    expect(readingValue(context.previous), closeTo(6.0, 0.001));
    expect(readingValue(context.latest), closeTo(6.4, 0.001));
    expect(context.weightPrevious!.formattedValue, startsWith('70'));
    expect(context.weightLatest!.formattedValue, startsWith('72'));
    expect(context.stepsPrevious!.formattedValue, '4000 steps');
    expect(context.stepsLatest!.formattedValue, '9000 steps');

    final overlay = await service.overlayMetricIds(
      profileId: 'p1',
      start: DateTime(2026, 6, 1),
      end: DateTime(2026, 12, 1),
    );
    expect((overlay as Success<List<String>>).value, ['body_weight', 'steps']);
  });
}
