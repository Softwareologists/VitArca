import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/features/parsing/domain/extraction_benchmark.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/local_model_models.dart';

void main() {
  late MetricNormalizer normalizer;
  late ExtractionBenchmarkEvaluator evaluator;
  late List<BenchmarkLabReportCase> corpus;

  setUpAll(() async {
    final corpusFile = File(
      'tool/benchmark/corpus/public_anonymized_lab_reports.json',
    );
    expect(await corpusFile.exists(), isTrue);
    corpus = BenchmarkCorpusParser.parseJson(await corpusFile.readAsString());
  });

  setUp(() {
    normalizer = MetricNormalizer();
    evaluator = ExtractionBenchmarkEvaluator(normalizer);
  });

  test(
    'public anonymized lab report corpus loads all 5 diverse layout cases',
    () {
      expect(corpus, hasLength(5));
      expect(
        corpus.map((c) => c.id),
        containsAll([
          'us_cmp_cbc_lipid_tabular',
          'labcorp_thyroid_glycemic_flags',
          'eu_synlab_si_multipage',
          'indian_lab_method_annotated',
          'ocr_noisy_scanned_report',
        ]),
      );
      for (final testCase in corpus) {
        expect(testCase.expectedObservations, isNotEmpty);
        expect(testCase.document.pages, isNotEmpty);
      }
    },
  );

  test('heuristic baseline benchmark produces reproducible metrics and highlights non-tabular gaps', () async {
    final metrics = await evaluator.evaluateExtractor(
      extractor: HeuristicReportExtractor(normalizer),
      cases: corpus,
      modelId: 'heuristic_baseline',
      samplePeakRamMb: () => 216.0,
    );

    expect(metrics.totalCases, equals(5));
    expect(metrics.jsonValidRate, equals(1.0));
    expect(metrics.observationPrecision, greaterThan(0.80));
    expect(metrics.observationRecall, greaterThan(0.70));
    expect(metrics.observationF1, greaterThan(0.75));
    expect(metrics.valueExactMatchRate, equals(1.0));
    expect(metrics.unitAccuracy, greaterThan(0.90));
    expect(metrics.referenceRangeAccuracy, greaterThan(0.90));
    expect(metrics.meanLatencyMs, greaterThanOrEqualTo(0.0));
    expect(metrics.peakRamMb, equals(216.0));

    final byId = {for (final r in metrics.caseResults) r.caseId: r};
    expect(
      byId['labcorp_thyroid_glycemic_flags']?.matchedObservations,
      equals(6),
    );
    expect(byId['eu_synlab_si_multipage']?.matchedObservations, equals(6));
    expect(
      byId['ocr_noisy_scanned_report']!.matchedObservations,
      lessThan(byId['ocr_noisy_scanned_report']!.expectedObservations),
    );
  });

  test('evaluateRawLlmOutputs scores valid, fenced, and malformed JSON outputs accurately', () {
    final cleanOutputs =
        <String, ({String rawOutput, double latencyMs, double peakRamMb})>{};
    for (final testCase in corpus) {
      final jsonPayload = jsonEncode({
        'vendorName': testCase.expectedVendorName,
        'reportTitle': testCase.title,
        'observations': [
          for (final obs in testCase.expectedObservations)
            {
              'label': obs.label,
              'numericValue': obs.numericValue,
              'textValue': obs.textValue,
              'unit': obs.unit,
              'refLow': obs.refLow,
              'refHigh': obs.refHigh,
              'sourcePage': 1,
            },
        ],
      });
      cleanOutputs[testCase.id] = (
        rawOutput: '```json\n$jsonPayload\n```',
        latencyMs: 620.0,
        peakRamMb: 1520.0,
      );
    }

    final perfectMetrics = evaluator.evaluateRawLlmOutputs(
      extractorId: 'local_llm',
      modelId: 'qwen2_5_1_5b_q4',
      cases: corpus,
      outputsByCaseId: cleanOutputs,
    );
    expect(perfectMetrics.jsonValidRate, equals(1.0));
    expect(perfectMetrics.observationF1, equals(1.0));
    expect(perfectMetrics.valueExactMatchRate, equals(1.0));
    expect(perfectMetrics.unitAccuracy, equals(1.0));
    expect(perfectMetrics.referenceRangeAccuracy, equals(1.0));
    expect(perfectMetrics.meanLatencyMs, closeTo(620.0, 0.01));
    expect(perfectMetrics.peakRamMb, equals(1520.0));

    final degradedOutputs =
        Map<
          String,
          ({String rawOutput, double latencyMs, double peakRamMb})
        >.from(cleanOutputs);
    degradedOutputs['ocr_noisy_scanned_report'] = (
      rawOutput: 'Not valid JSON at all',
      latencyMs: 950.0,
      peakRamMb: 1580.0,
    );

    final degradedMetrics = evaluator.evaluateRawLlmOutputs(
      extractorId: 'local_llm',
      modelId: 'nuextract_tiny_0_5b_q4',
      cases: corpus,
      outputsByCaseId: degradedOutputs,
    );
    expect(degradedMetrics.jsonValidRate, closeTo(0.8, 0.001));
    expect(degradedMetrics.observationRecall, lessThan(1.0));
    expect(degradedMetrics.p95LatencyMs, equals(950.0));
    expect(degradedMetrics.peakRamMb, equals(1580.0));
  });

  test('LocalModelCatalog.builtIn satisfies hardware-adaptive tier and integrity invariants', () {
    final models = LocalModelCatalog.builtIn;
    expect(models.length, greaterThanOrEqualTo(7));

    final ids = models.map((m) => m.id).toSet();
    expect(ids.length, equals(models.length));

    final shaRegex = RegExp(r'^[0-9a-f]{64}$');
    for (final spec in models) {
      expect(spec.downloadUrl, startsWith('https://'));
      expect(shaRegex.hasMatch(spec.sha256), isTrue, reason: spec.id);
      expect(spec.expectedSizeBytes, greaterThan(0));
      expect(spec.minRamMb, greaterThanOrEqualTo(2048));
      expect(spec.minFreeStorageMb, greaterThanOrEqualTo(1024));
      expect(spec.minAvailableRamMb, greaterThan(0));
    }

    expect(
      models.any(
        (m) => m.tier == ModelRamTier.ultraLight && m.minRamMb == 2048,
      ),
      isTrue,
    );
    expect(
      models.any((m) => m.modality == ModelModality.visionLanguage),
      isTrue,
    );
    expect(models.any((m) => m.modality == ModelModality.textOnly), isTrue);
  });
}
