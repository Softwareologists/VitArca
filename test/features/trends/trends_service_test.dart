import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/match_rule_repository.dart';
import 'package:vitarca/core/normalization/match_rule_service.dart';
import 'package:vitarca/core/normalization/match_rules.dart';
import 'package:vitarca/core/normalization/metric_display_formatter.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/trends/domain/trend_models.dart';
import 'package:vitarca/features/trends/domain/trends_service.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late MetricNormalizer normalizer;
  late TrendsService service;

  const conventionalPrefs = UnitPreferences(
    defaultSystem: UnitSystem.conventional,
  );
  const siPrefs = UnitPreferences(defaultSystem: UnitSystem.si);

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_trends_svc_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'trends_svc.db')),
        passphrase: 'trends-svc-test-key',
        runInBackground: false,
      ),
    );
    final payloadCodec = CompressedPayloadCodec(HostZstdCompressionCodec());
    normalizer = MetricNormalizer();
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    service = TrendsService(
      recordRepository: fhirRepo,
      metricNormalizer: normalizer,
      formatter: MetricDisplayFormatter(normalizer),
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );

    const vitArcaProv = SourceProvenance(
      sourceType: RecordSourceType.manual,
      sourceName: 'VitArca',
    );
    await fhirRepo.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Aarav',
        provenance: vitArcaProv,
      ),
    );
    await fhirRepo.savePatient(
      const FhirPatient(id: 'p2', displayName: 'Maya', provenance: vitArcaProv),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('normalizes multi-lab mixed-unit observations onto one series with stepped reference bands and converts units cleanly', () async {
    const thyrocare = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Thyrocare',
    );
    const apollo = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo Diagnostics',
    );
    const lal = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Dr Lal PathLabs',
    );
    const hc = SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Health Connect',
      sourceRecordId: 'hc-glu-1',
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-thyro',
        patientId: 'p1',
        title: 'Annual Check',
        effectiveDateTime: DateTime.utc(2024, 11, 20),
        observationIds: const ['o-glu-1'],
        provenance: thyrocare,
      ),
      observations: [
        FhirObservation(
          id: 'o-glu-1',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: DateTime.utc(2024, 11, 20),
          valueQuantity: const FhirQuantity(value: 88, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          provenance: thyrocare,
        ),
      ],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-apollo',
        patientId: 'p1',
        title: 'Metabolic Panel',
        effectiveDateTime: DateTime.utc(2025, 8, 10),
        observationIds: const ['o-glu-2'],
        provenance: apollo,
      ),
      observations: [
        FhirObservation(
          id: 'o-glu-2',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Blood Sugar'),
          effectiveDateTime: DateTime.utc(2025, 8, 10),
          valueQuantity: const FhirQuantity(value: 5.8, unit: 'mmol/L'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
              high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
            ),
          ],
          provenance: apollo,
        ),
      ],
    );

    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'o-glu-3',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Blood Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 15),
        valueQuantity: const FhirQuantity(value: 96, unit: 'mg/dL'),
        provenance: hc,
      ),
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-lal',
        patientId: 'p1',
        title: 'Diabetes Screen',
        effectiveDateTime: DateTime.utc(2026, 9, 23),
        observationIds: const ['o-glu-4', 'o-ldl-1'],
        provenance: lal,
      ),
      observations: [
        FhirObservation(
          id: 'o-glu-4',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 74, unit: 'mg/dL'),
              high: FhirQuantity(value: 106, unit: 'mg/dL'),
            ),
          ],
          provenance: lal,
        ),
        FhirObservation(
          id: 'o-ldl-1',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 85, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(high: FhirQuantity(value: 99, unit: 'mg/dL')),
          ],
          provenance: lal,
        ),
      ],
    );

    // Profile p2 observation must stay isolated.
    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'o-p2-glu',
        patientId: 'p2',
        code: const FhirCodeableConcept(text: 'Fasting Glucose'),
        effectiveDateTime: DateTime.utc(2026, 10, 1),
        valueQuantity: const FhirQuantity(value: 200, unit: 'mg/dL'),
        provenance: lal,
      ),
    );

    final overviewAll = (await service.loadTrendsOverview(
      profileId: 'p1',
      preferences: conventionalPrefs,
    ) as Success<TrendsOverviewData>).value;
    expect(overviewAll.totalMetricCount, equals(2));
    expect(overviewAll.flaggedMetricCount, equals(1));
    expect(overviewAll.panels, hasLength(2));
    expect(
      overviewAll.panels.first.panelName,
      equals('Blood Sugar & Metabolic'),
    );

    final gluCard = overviewAll.panels.first.metrics.single;
    expect(gluCard.canonicalCode, equals('2345-7'));
    expect(gluCard.readingCount, equals(4));
    expect(gluCard.formattedLatestValue, equals('112'));
    expect(gluCard.latestUnit, equals('mg/dL'));
    expect(gluCard.isFlagged, isTrue);
    expect(gluCard.sparkPoints, hasLength(4));

    final overviewFlagged = (await service.loadTrendsOverview(
      profileId: 'p1',
      preferences: conventionalPrefs,
      filter: TrendFilterMode.outOfRange,
    ) as Success<TrendsOverviewData>).value;
    expect(overviewFlagged.panels, hasLength(1));
    expect(overviewFlagged.totalMetricCount, equals(2));
    expect(overviewFlagged.flaggedMetricCount, equals(1));

    final detailConv = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: '2345-7',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(detailConv.activeUnit, equals('mg/dL'));
    expect(detailConv.availableUnits, equals(['mg/dL', 'mmol/L']));
    expect(detailConv.allPoints, hasLength(4));
    expect(detailConv.distinctSourceCount, equals(4));
    expect(detailConv.hasMixedUnitSources, isTrue);
    expect(detailConv.deltaPositive, isTrue);
    expect(detailConv.formattedDelta, equals('16'));

    // Apollo mmol/L point normalized into mg/dL.
    final apolloPt = detailConv.allPoints[1];
    expect(apolloPt.value, closeTo(104.5, 0.2));
    expect(apolloPt.status, equals(TrendPointStatus.high));
    expect(apolloPt.wasConverted, isTrue);
    expect(apolloPt.reportedDisplay, equals('5.8 mmol/L'));
    expect(apolloPt.reportTitle, equals('Metabolic Panel'));

    // Stepped reference bands reflect differing lab ranges (70-99 vs 74-106).
    expect(detailConv.bandSegments, hasLength(4));
    expect(detailConv.bandSegments[0].low, closeTo(70, 0.1));
    expect(detailConv.bandSegments[0].high, closeTo(99, 0.1));
    expect(detailConv.bandSegments[3].low, closeTo(74, 0.1));
    expect(detailConv.bandSegments[3].high, closeTo(106, 0.1));

    // Switch to SI mmol/L.
    final detailSi = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: '2345-7',
      preferences: siPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(detailSi.activeUnit, equals('mmol/L'));
    expect(detailSi.allPoints[1].value, closeTo(5.8, 0.05));
    expect(detailSi.allPoints[1].wasConverted, isFalse);
    expect(detailSi.allPoints[3].value, closeTo(112 / 18.0182, 0.05));
    expect(detailSi.allPoints[3].formattedValue, equals('6.2'));
    expect(detailSi.allPoints[3].wasConverted, isTrue);
    expect(detailSi.allPoints[3].reportedDisplay, equals('112 mg/dL'));
    expect(detailSi.bandSegments[3].low, closeTo(74 / 18.0182, 0.05));
    expect(detailSi.bandSegments[3].high, closeTo(106 / 18.0182, 0.05));

    // Time range 6M includes only 2026-09-23 relative to 2026-12-15.
    final detail6M = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: '2345-7',
      preferences: conventionalPrefs,
      range: TrendTimeRange.sixMonths,
    ) as Success<MetricTrendDetail?>).value!;
    expect(detail6M.allPoints, hasLength(4));
    expect(detail6M.visiblePoints, hasLength(1));
    expect(detail6M.visiblePoints.single.observationId, equals('o-glu-4'));
  });

  test('degrades cleanly for single reading, qualitative, missing-range, and unconvertible observations', () async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-edge',
        patientId: 'p1',
        title: 'Mixed Edge Panel',
        effectiveDateTime: DateTime.utc(2026, 5, 1),
        observationIds: const [
          'o-vitd',
          'o-urine-1',
          'o-custom-1',
          'o-glu-bad',
          'o-glu-missing',
        ],
        provenance: lab,
      ),
      observations: [
        FhirObservation(
          id: 'o-vitd',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Vitamin D'),
          effectiveDateTime: DateTime.utc(2026, 5, 1),
          valueQuantity: const FhirQuantity(value: 31, unit: 'ng/mL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 30, unit: 'ng/mL'),
              high: FhirQuantity(value: 100, unit: 'ng/mL'),
            ),
          ],
          provenance: lab,
        ),
        FhirObservation(
          id: 'o-urine-1',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Urine Protein'),
          effectiveDateTime: DateTime.utc(2026, 5, 1),
          valueString: 'Trace',
          referenceRange: const [FhirReferenceRange(text: 'Negative')],
          interpretation: ObservationInterpretation.abnormal,
          provenance: lab,
        ),
        FhirObservation(
          id: 'o-custom-1',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Custom Marker'),
          effectiveDateTime: DateTime.utc(2026, 5, 1),
          valueQuantity: const FhirQuantity(value: 175, unit: 'U/L'),
          provenance: lab,
        ),
        FhirObservation(
          id: 'o-glu-bad',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 5, 1),
          valueQuantity: const FhirQuantity(value: 104, unit: 'mg%'),
          provenance: lab,
        ),
        FhirObservation(
          id: 'o-glu-missing',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 5, 2),
          valueQuantity: const FhirQuantity(value: 92, unit: ''),
          provenance: lab,
        ),
      ],
    );

    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'o-urine-2',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Urine Protein'),
        effectiveDateTime: DateTime.utc(2026, 10, 1),
        valueString: 'Negative',
        referenceRange: const [FhirReferenceRange(text: 'Negative')],
        interpretation: ObservationInterpretation.normal,
        provenance: lab,
      ),
    );
    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'o-custom-2',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Custom Marker'),
        effectiveDateTime: DateTime.utc(2026, 10, 1),
        valueQuantity: const FhirQuantity(value: 190, unit: 'U/L'),
        provenance: lab,
      ),
    );

    // Single reading
    final vitD = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: 'custom:vitamin_d',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(vitD.isSingleReading, isTrue);
    expect(vitD.visiblePoints, hasLength(1));
    expect(vitD.minX, lessThan(vitD.visiblePoints.single.x));
    expect(vitD.maxX, greaterThan(vitD.visiblePoints.single.x));
    expect(vitD.bandSegments.single.hasBand, isTrue);

    // Qualitative metric
    final urine = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: 'custom:urine_protein',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(urine.kind, equals(TrendMetricKind.graded));
    expect(urine.qualitativeReadings, isEmpty);
    expect(urine.visiblePoints.map((p) => p.formattedValue), [
      'Trace',
      'Negative',
    ]);
    expect(urine.visiblePoints.first.status, TrendPointStatus.high);
    expect(urine.visiblePoints.last.status, TrendPointStatus.normal);

    // No reference range
    final customNoRange = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: 'custom:custom_marker',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(customNoRange.kind, equals(TrendMetricKind.numeric));
    expect(customNoRange.hasAnyReferenceRange, isFalse);
    expect(customNoRange.bandSegments.every((s) => !s.hasBand), isTrue);
    expect(
      customNoRange.visiblePoints.every(
        (p) => p.status == TrendPointStatus.noRange,
      ),
      isTrue,
    );

    // Unconvertible + missing unit quarantined from plot
    final gluUnplotted = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: '2345-7',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;
    expect(gluUnplotted.kind, equals(TrendMetricKind.unconvertibleOnly));
    expect(gluUnplotted.allPoints, isEmpty);
    expect(gluUnplotted.unplottedReadings, hasLength(2));
    expect(
      gluUnplotted.unplottedReadings.first.rawValueDisplay,
      equals('104 mg%'),
    );
    expect(
      gluUnplotted.unplottedReadings.last.reason,
      contains('Missing unit'),
    );
  });

  test(
    'groups urine results under Urine Analysis with a specimen tag',
    () async {
      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      );
      FhirObservation ph(String id, double value, Specimen? specimen) =>
          FhirObservation(
            id: id,
            patientId: 'p1',
            code: const FhirCodeableConcept(text: 'pH'),
            effectiveDateTime: DateTime.utc(2026, 6, 1),
            valueQuantity: FhirQuantity(value: value, unit: ''),
            specimen: specimen,
            sectionHeading: specimen == Specimen.urine
                ? 'URINE EXAMINATION'
                : null,
            provenance: lab,
          );
      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'r-ph',
          patientId: 'p1',
          title: 'Routine',
          effectiveDateTime: DateTime.utc(2026, 6, 1),
          observationIds: const ['o-ph-urine', 'o-ph-blood'],
          provenance: lab,
        ),
        observations: [
          ph('o-ph-urine', 6.0, Specimen.urine),
          ph('o-ph-blood', 7.4, null),
        ],
      );

      final result = await service.loadTrendsOverview(
        profileId: 'p1',
        preferences: conventionalPrefs,
      );

      final overview = (result as Success<TrendsOverviewData>).value;
      final namesByPanel = {
        for (final panel in overview.panels)
          panel.panelName: [for (final card in panel.metrics) card.displayName],
      };
      expect(namesByPanel['Urine Analysis'], ['pH · Urine']);
      expect(namesByPanel['Other Results'], ['pH']);
    },
  );

  test('charts dipstick results as grades', () async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    for (final (id, month, text) in [
      ('o-prot-1', 1, 'Trace'),
      ('o-prot-2', 2, '1+'),
      ('o-prot-3', 3, '2+'),
    ]) {
      await fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: id,
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Protein'),
          effectiveDateTime: DateTime.utc(2026, month, 1),
          valueString: text,
          provenance: lab,
        ),
      );
    }

    final detail = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: 'custom:protein',
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;

    expect(detail.kind, TrendMetricKind.graded);
    expect(detail.allPoints.map((p) => p.value), [1, 2, 3]);
    expect(detail.allPoints.map((p) => p.formattedValue), [
      'Trace',
      '1+',
      '2+',
    ]);
    expect(detail.gradeLabels!.take(3), ['Nil', 'Trace', '1+']);

    final overview = (await service.loadTrendsOverview(
      profileId: 'p1',
      preferences: conventionalPrefs,
    ) as Success<TrendsOverviewData>).value;
    final card = overview.panels
        .expand((panel) => panel.metrics)
        .singleWhere((m) => m.canonicalCode == 'custom:protein');
    expect(card.kind, TrendMetricKind.graded);
    expect(card.sparkPoints.map((p) => p.value), [1, 2, 3]);
    expect(card.formattedLatestValue, '2+');
  });

  test('plots a count range at its midpoint', () async {
    await fhirRepo.saveStandaloneObservation(
      FhirObservation(
        id: 'o-pus-1',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Pus Cells'),
        effectiveDateTime: DateTime.utc(2026, 4, 1),
        valueString: '2-4 /hpf',
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'City Lab',
        ),
      ),
    );
    final overview = (await service.loadTrendsOverview(
      profileId: 'p1',
      preferences: conventionalPrefs,
    ) as Success<TrendsOverviewData>).value;
    final card = overview.panels.expand((panel) => panel.metrics).single;

    final detail = (await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: card.canonicalCode,
      preferences: conventionalPrefs,
    ) as Success<MetricTrendDetail?>).value!;

    expect(detail.kind, TrendMetricKind.numeric);
    expect(detail.allPoints, hasLength(1));
    expect(detail.allPoints.single.value, 3);
    expect(detail.allPoints.single.formattedValue, '2-4 /hpf');
  });

  test('joins a custom metric reported in two units', () async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    FhirObservation ferritin(
      String id,
      DateTime date,
      double value,
      String unit,
      double low,
      double high,
    ) => FhirObservation(
      id: id,
      patientId: 'p1',
      code: const FhirCodeableConcept(text: 'Ferritin'),
      effectiveDateTime: date,
      valueQuantity: FhirQuantity(value: value, unit: unit),
      referenceRange: [
        FhirReferenceRange(
          low: FhirQuantity(value: low, unit: unit),
          high: FhirQuantity(value: high, unit: unit),
        ),
      ],
      provenance: lab,
    );
    final dates = [
      DateTime.utc(2026, 1, 5),
      DateTime.utc(2026, 4, 5),
      DateTime.utc(2026, 8, 5),
    ];
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-ferritin',
        patientId: 'p1',
        title: 'Iron studies',
        effectiveDateTime: dates.first,
        observationIds: const ['f1', 'f2', 'f3'],
        provenance: lab,
      ),
      observations: [
        ferritin('f1', dates[0], 100, 'ng/mL', 30, 400),
        ferritin('f2', dates[1], 0.12, 'mg/L', 0.02, 0.3),
        ferritin('f3', dates[2], 90, 'ng/mL', 30, 400),
      ],
    );

    final result = await service.loadMetricDetail(
      profileId: 'p1',
      canonicalCode: 'custom:ferritin',
      preferences: conventionalPrefs,
    );

    final detail = (result as Success<MetricTrendDetail?>).value!;
    expect(detail.activeUnit, 'ng/mL');
    expect(detail.unplottedReadings, isEmpty);
    final values = [for (final p in detail.allPoints) p.value];
    expect(values[0], closeTo(100, 1e-9));
    expect(values[1], closeTo(120, 1e-9));
    expect(values[2], closeTo(90, 1e-9));
    expect(detail.allPoints[1].refLow, closeTo(20, 1e-9));
    expect(detail.allPoints[1].refHigh, closeTo(300, 1e-9));
  });

  test('merges past readings when a match is accepted and splits them when removed', () async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    FhirObservation creatinine(String id, String label, DateTime date) =>
        FhirObservation(
          id: id,
          patientId: 'p1',
          code: FhirCodeableConcept(text: label),
          effectiveDateTime: date,
          valueQuantity: const FhirQuantity(value: 1.0, unit: 'mg/dL'),
          provenance: lab,
        );
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-kidney',
        patientId: 'p1',
        title: 'Kidney panel',
        effectiveDateTime: DateTime.utc(2026, 3, 1),
        observationIds: const ['c1', 'c2'],
        provenance: lab,
      ),
      observations: [
        creatinine('c1', 'Creatinine', DateTime.utc(2026, 3, 1)),
        creatinine('c2', 'Creat Enzymatic', DateTime.utc(2026, 6, 1)),
      ],
    );
    final rules = MatchRuleService(
      repository: MatchRuleRepository(db),
      normalizer: normalizer,
      reindex: fhirRepo.reindexObservationsFromFhirBlobs,
    );
    Future<Map<String, int>> countsByCode() async {
      final overviews = (await fhirRepo.listMetricSeriesOverviews(
        'p1',
      ) as Success<List<ProfileMetricOverview>>).value;
      return {for (final o in overviews) o.canonicalCode: o.observationCount};
    }

    expect((await countsByCode())['2160-0'], 1);

    final accepted = await rules.acceptMatch(
      label: 'Creat Enzymatic',
      specimen: Specimen.unknown,
      candidate: const MatchCandidate(
        code: '2160-0',
        name: 'Creatinine',
        tier: MatchTier.fuzzy,
      ),
    );
    final merged = await countsByCode();
    expect(merged['2160-0'], 2);
    expect(merged.keys.where((c) => c.startsWith('custom:')), isEmpty);

    final rule = (accepted as Success<MatchRule>).value;
    expect(await rules.removeRule(rule.id), isA<Success<void>>());
    final split = await countsByCode();
    expect(split['2160-0'], 1);
    expect(split.keys.where((c) => c.startsWith('custom:')), hasLength(1));
  });

  test('menstrual readings never become a trend card', () async {
    const prov = SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Health Connect',
    );
    for (final (id, loinc, name, value, unit) in [
      ('m1', '8665-2', 'Menstrual Period Start', 1.0, '1'),
      ('w1', '29463-7', 'Body Weight', 70.0, 'kg'),
    ]) {
      await fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: id,
          patientId: 'p1',
          code: FhirCodeableConcept(
            coding: [
              FhirCoding(
                system: 'http://loinc.org',
                code: loinc,
                display: name,
              ),
            ],
            text: name,
          ),
          effectiveDateTime: DateTime.utc(2026, 12, 10),
          valueQuantity: FhirQuantity(value: value, unit: unit),
          provenance: prov,
        ),
      );
    }

    final overview = await service.loadTrendsOverview(
      profileId: 'p1',
      preferences: siPrefs,
    );

    expect((overview as Success<TrendsOverviewData>).value.totalMetricCount, 1);
  });
}
