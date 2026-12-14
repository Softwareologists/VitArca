import 'dart:convert';
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';

class BenchmarkObservationTruth extends Equatable {
  const BenchmarkObservationTruth({
    required this.label,
    this.canonicalCode,
    this.numericValue,
    this.textValue,
    this.unit,
    this.refLow,
    this.refHigh,
  });

  final String label;
  final String? canonicalCode;
  final double? numericValue;
  final String? textValue;
  final String? unit;
  final double? refLow;
  final double? refHigh;

  @override
  List<Object?> get props => [
    label,
    canonicalCode,
    numericValue,
    textValue,
    unit,
    refLow,
    refHigh,
  ];
}

class BenchmarkLabReportCase extends Equatable {
  const BenchmarkLabReportCase({
    required this.id,
    required this.title,
    required this.sourceAttribution,
    required this.layoutCategory,
    required this.document,
    required this.expectedVendorName,
    required this.expectedObservations,
    this.expectedReportDate,
  });

  final String id;
  final String title;
  final String sourceAttribution;
  final String layoutCategory;
  final IngestedPdfDocument document;
  final String expectedVendorName;
  final DateTime? expectedReportDate;
  final List<BenchmarkObservationTruth> expectedObservations;

  @override
  List<Object?> get props => [
    id,
    title,
    sourceAttribution,
    layoutCategory,
    document,
    expectedVendorName,
    expectedReportDate,
    expectedObservations,
  ];
}

class BenchmarkCaseRunResult extends Equatable {
  const BenchmarkCaseRunResult({
    required this.caseId,
    required this.jsonValid,
    required this.latencyMs,
    required this.peakRamMb,
    required this.matchedObservations,
    required this.expectedObservations,
    required this.extractedObservations,
    required this.valueExactMatches,
    required this.unitMatches,
    required this.unitTotal,
    required this.rangeMatches,
    required this.rangeTotal,
    this.errorMessage,
  });

  final String caseId;
  final bool jsonValid;
  final double latencyMs;
  final double peakRamMb;
  final int matchedObservations;
  final int expectedObservations;
  final int extractedObservations;
  final int valueExactMatches;
  final int unitMatches;
  final int unitTotal;
  final int rangeMatches;
  final int rangeTotal;
  final String? errorMessage;

  @override
  List<Object?> get props => [
    caseId,
    jsonValid,
    latencyMs,
    peakRamMb,
    matchedObservations,
    expectedObservations,
    extractedObservations,
    valueExactMatches,
    unitMatches,
    unitTotal,
    rangeMatches,
    rangeTotal,
    errorMessage,
  ];
}

class BenchmarkMetrics extends Equatable {
  const BenchmarkMetrics({
    required this.extractorId,
    required this.totalCases,
    required this.jsonValidRate,
    required this.observationPrecision,
    required this.observationRecall,
    required this.observationF1,
    required this.valueExactMatchRate,
    required this.unitAccuracy,
    required this.referenceRangeAccuracy,
    required this.meanLatencyMs,
    required this.p95LatencyMs,
    required this.peakRamMb,
    required this.caseResults,
    this.modelId,
  });

  final String extractorId;
  final String? modelId;
  final int totalCases;
  final double jsonValidRate;
  final double observationPrecision;
  final double observationRecall;
  final double observationF1;
  final double valueExactMatchRate;
  final double unitAccuracy;
  final double referenceRangeAccuracy;
  final double meanLatencyMs;
  final double p95LatencyMs;
  final double peakRamMb;
  final List<BenchmarkCaseRunResult> caseResults;

  @override
  List<Object?> get props => [
    extractorId,
    modelId,
    totalCases,
    jsonValidRate,
    observationPrecision,
    observationRecall,
    observationF1,
    valueExactMatchRate,
    unitAccuracy,
    referenceRangeAccuracy,
    meanLatencyMs,
    p95LatencyMs,
    peakRamMb,
    caseResults,
  ];
}

class BenchmarkCorpusParser {
  static List<BenchmarkLabReportCase> parseJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<Object?, Object?>) {
      throw const FormatException(
        'Benchmark corpus root must be a JSON object.',
      );
    }
    final rawCases = decoded['cases'];
    if (rawCases is! List<Object?>) {
      throw const FormatException('Benchmark corpus missing "cases" list.');
    }

    final cases = <BenchmarkLabReportCase>[];
    for (final item in rawCases) {
      if (item is! Map<Object?, Object?>) {
        throw const FormatException('Benchmark case must be a JSON object.');
      }
      cases.add(_parseCase(item));
    }
    return cases;
  }

  static BenchmarkLabReportCase _parseCase(Map<Object?, Object?> json) {
    final id = _requireString(json, 'id');
    final title = _requireString(json, 'title');
    final sourceAttribution = _requireString(json, 'sourceAttribution');
    final layoutCategory = _requireString(json, 'layoutCategory');
    final fileName = _requireString(json, 'fileName');
    final expectedVendorName = _requireString(json, 'expectedVendorName');
    final rawDate = _optionalString(json['expectedReportDate']);
    final expectedReportDate = rawDate != null ? DateTime.parse(rawDate) : null;

    final rawPages = json['pages'];
    if (rawPages is! List<Object?> || rawPages.isEmpty) {
      throw FormatException('Benchmark case "$id" missing pages.');
    }

    final pages = <IngestedPdfPage>[];
    for (final rawPage in rawPages) {
      if (rawPage is! Map<Object?, Object?>) {
        throw FormatException('Invalid page entry in case "$id".');
      }
      final pageNumber = _asInt(rawPage['pageNumber']) ?? 1;
      final fullText = _requireString(rawPage, 'fullText');
      final isLikelyScanned = rawPage['isLikelyScanned'] == true;
      pages.add(
        IngestedPdfPage(
          pageNumber: pageNumber,
          width: 595,
          height: 842,
          fullText: fullText,
          blocks: const [],
          isLikelyScanned: isLikelyScanned,
        ),
      );
    }

    final rawExpected = json['expectedObservations'];
    if (rawExpected is! List<Object?> || rawExpected.isEmpty) {
      throw FormatException(
        'Benchmark case "$id" missing expectedObservations.',
      );
    }

    final expectedObservations = <BenchmarkObservationTruth>[];
    for (final entry in rawExpected) {
      if (entry is! Map<Object?, Object?>) {
        throw FormatException('Invalid observation truth in case "$id".');
      }
      expectedObservations.add(
        BenchmarkObservationTruth(
          label: _requireString(entry, 'label'),
          canonicalCode: _optionalString(entry['canonicalCode']),
          numericValue: _asDouble(entry['numericValue']),
          textValue: _optionalString(entry['textValue']),
          unit: _optionalString(entry['unit']),
          refLow: _asDouble(entry['refLow']),
          refHigh: _asDouble(entry['refHigh']),
        ),
      );
    }

    final totalChars = pages.fold<int>(
      0,
      (sum, page) => sum + page.fullText.length,
    );

    return BenchmarkLabReportCase(
      id: id,
      title: title,
      sourceAttribution: sourceAttribution,
      layoutCategory: layoutCategory,
      document: IngestedPdfDocument(
        fileName: fileName,
        sha256: 'bench-$id',
        sizeBytes: totalChars,
        pages: pages,
      ),
      expectedVendorName: expectedVendorName,
      expectedReportDate: expectedReportDate,
      expectedObservations: expectedObservations,
    );
  }

  static String _requireString(Map<Object?, Object?> json, String key) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value;
    }
    throw FormatException('Missing or invalid string field "$key".');
  }

  static String? _optionalString(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return null;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return null;
  }
}

class ExtractionBenchmarkEvaluator {
  ExtractionBenchmarkEvaluator(
    this._normalizer, {
    LlmExtractionJsonParser? jsonParser,
  }) : _jsonParser = jsonParser ?? LlmExtractionJsonParser(_normalizer);

  final MetricNormalizer _normalizer;
  final LlmExtractionJsonParser _jsonParser;

  Future<BenchmarkMetrics> evaluateExtractor({
    required ReportExtractor extractor,
    required List<BenchmarkLabReportCase> cases,
    String? modelId,
    double Function()? samplePeakRamMb,
  }) async {
    final caseResults = <BenchmarkCaseRunResult>[];
    for (final testCase in cases) {
      final sw = Stopwatch()..start();
      final result = await extractor.extract(testCase.document);
      sw.stop();

      final latencyMs = sw.elapsedMicroseconds / 1000.0;
      final peakRamMb = samplePeakRamMb?.call() ?? 0.0;

      caseResults.add(
        _scoreCaseResult(
          testCase: testCase,
          extractionResult: result,
          latencyMs: latencyMs,
          peakRamMb: peakRamMb,
        ),
      );
    }

    return _aggregate(
      extractorId: extractor.extractorId,
      modelId: modelId,
      caseResults: caseResults,
    );
  }

  BenchmarkMetrics evaluateRawLlmOutputs({
    required String extractorId,
    required String modelId,
    required List<BenchmarkLabReportCase> cases,
    required Map<
      String,
      ({String rawOutput, double latencyMs, double peakRamMb})
    >
    outputsByCaseId,
  }) {
    final caseResults = <BenchmarkCaseRunResult>[];
    for (final testCase in cases) {
      final output = outputsByCaseId[testCase.id];
      if (output == null) {
        caseResults.add(
          BenchmarkCaseRunResult(
            caseId: testCase.id,
            jsonValid: false,
            latencyMs: 0,
            peakRamMb: 0,
            matchedObservations: 0,
            expectedObservations: testCase.expectedObservations.length,
            extractedObservations: 0,
            valueExactMatches: 0,
            unitMatches: 0,
            unitTotal: 0,
            rangeMatches: 0,
            rangeTotal: 0,
            errorMessage: 'Missing output for case ${testCase.id}.',
          ),
        );
        continue;
      }

      final parsed = _jsonParser.parseResponse(
        rawOutput: output.rawOutput,
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: testCase.document.fileName,
      );
      caseResults.add(
        _scoreCaseResult(
          testCase: testCase,
          extractionResult: parsed,
          latencyMs: output.latencyMs,
          peakRamMb: output.peakRamMb,
        ),
      );
    }

    return _aggregate(
      extractorId: extractorId,
      modelId: modelId,
      caseResults: caseResults,
    );
  }

  BenchmarkCaseRunResult _scoreCaseResult({
    required BenchmarkLabReportCase testCase,
    required Result<ParsedReportDraft> extractionResult,
    required double latencyMs,
    required double peakRamMb,
  }) {
    return extractionResult.when(
      success: (draft) {
        final unmatched = [...draft.observations];
        var matchedCount = 0;
        var valueExactMatches = 0;
        var unitMatches = 0;
        var unitTotal = 0;
        var rangeMatches = 0;
        var rangeTotal = 0;

        for (final truth in testCase.expectedObservations) {
          final matchIndex = _findMatchingObservationIndex(truth, unmatched);
          if (matchIndex < 0) continue;

          final extracted = unmatched.removeAt(matchIndex);
          matchedCount++;

          if (_valuesMatch(truth, extracted)) {
            valueExactMatches++;
          }

          if (truth.unit != null) {
            unitTotal++;
            if (_unitsMatch(truth.unit!, extracted.unit)) {
              unitMatches++;
            }
          }

          if (truth.refLow != null || truth.refHigh != null) {
            rangeTotal++;
            if (_rangesMatch(truth, extracted)) {
              rangeMatches++;
            }
          }
        }

        return BenchmarkCaseRunResult(
          caseId: testCase.id,
          jsonValid: true,
          latencyMs: latencyMs,
          peakRamMb: peakRamMb,
          matchedObservations: matchedCount,
          expectedObservations: testCase.expectedObservations.length,
          extractedObservations: draft.observations.length,
          valueExactMatches: valueExactMatches,
          unitMatches: unitMatches,
          unitTotal: unitTotal,
          rangeMatches: rangeMatches,
          rangeTotal: rangeTotal,
        );
      },
      failure: (error) => BenchmarkCaseRunResult(
        caseId: testCase.id,
        jsonValid: false,
        latencyMs: latencyMs,
        peakRamMb: peakRamMb,
        matchedObservations: 0,
        expectedObservations: testCase.expectedObservations.length,
        extractedObservations: 0,
        valueExactMatches: 0,
        unitMatches: 0,
        unitTotal: 0,
        rangeMatches: 0,
        rangeTotal: 0,
        errorMessage: error.message,
      ),
    );
  }

  int _findMatchingObservationIndex(
    BenchmarkObservationTruth truth,
    List<ExtractedObservationDraft> candidates,
  ) {
    final truthCode =
        truth.canonicalCode ??
        _normalizer.resolveMetric(truth.label)?.loincCode;
    if (truthCode != null) {
      for (var i = 0; i < candidates.length; i++) {
        final candidate = candidates[i];
        final candidateCode =
            candidate.canonicalCode ??
            _normalizer.resolveMetric(candidate.rawLabel)?.loincCode;
        if (candidateCode == truthCode) {
          return i;
        }
      }
    }

    final normalizedTruth = _normalizeText(truth.label);
    for (var i = 0; i < candidates.length; i++) {
      if (_normalizeText(candidates[i].rawLabel) == normalizedTruth) {
        return i;
      }
    }
    return -1;
  }

  bool _valuesMatch(
    BenchmarkObservationTruth truth,
    ExtractedObservationDraft extracted,
  ) {
    if (truth.numericValue != null) {
      final actual = extracted.numericValue;
      if (actual == null) return false;
      return (actual - truth.numericValue!).abs() <= 1e-3;
    }
    if (truth.textValue != null) {
      final actual = extracted.textValue;
      if (actual == null) return false;
      return _normalizeText(actual) == _normalizeText(truth.textValue!);
    }
    return false;
  }

  bool _unitsMatch(String expectedUnit, String? extractedUnit) {
    if (extractedUnit == null || extractedUnit.trim().isEmpty) return false;
    return UnitNormalizer.canonicalize(expectedUnit) ==
        UnitNormalizer.canonicalize(extractedUnit);
  }

  bool _rangesMatch(
    BenchmarkObservationTruth truth,
    ExtractedObservationDraft extracted,
  ) {
    return _optionalClose(truth.refLow, extracted.refLow) &&
        _optionalClose(truth.refHigh, extracted.refHigh);
  }

  bool _optionalClose(double? expected, double? actual) {
    if (expected == null && actual == null) return true;
    if (expected == null || actual == null) return false;
    return (expected - actual).abs() <= 1e-3;
  }

  String _normalizeText(String raw) {
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  BenchmarkMetrics _aggregate({
    required String extractorId,
    required String? modelId,
    required List<BenchmarkCaseRunResult> caseResults,
  }) {
    if (caseResults.isEmpty) {
      return BenchmarkMetrics(
        extractorId: extractorId,
        modelId: modelId,
        totalCases: 0,
        jsonValidRate: 0,
        observationPrecision: 0,
        observationRecall: 0,
        observationF1: 0,
        valueExactMatchRate: 0,
        unitAccuracy: 0,
        referenceRangeAccuracy: 0,
        meanLatencyMs: 0,
        p95LatencyMs: 0,
        peakRamMb: 0,
        caseResults: const [],
      );
    }

    var validJsonCount = 0;
    var totalMatched = 0;
    var totalExpected = 0;
    var totalExtracted = 0;
    var totalValueMatches = 0;
    var totalUnitMatches = 0;
    var totalUnits = 0;
    var totalRangeMatches = 0;
    var totalRanges = 0;
    var peakRamMb = 0.0;
    final latencies = <double>[];

    for (final c in caseResults) {
      if (c.jsonValid) validJsonCount++;
      totalMatched += c.matchedObservations;
      totalExpected += c.expectedObservations;
      totalExtracted += c.extractedObservations;
      totalValueMatches += c.valueExactMatches;
      totalUnitMatches += c.unitMatches;
      totalUnits += c.unitTotal;
      totalRangeMatches += c.rangeMatches;
      totalRanges += c.rangeTotal;
      peakRamMb = max(peakRamMb, c.peakRamMb);
      latencies.add(c.latencyMs);
    }

    latencies.sort();
    final meanLatency =
        latencies.fold<double>(0, (sum, item) => sum + item) / latencies.length;
    final p95Index = max(
      0,
      min(latencies.length - 1, (latencies.length * 0.95).ceil() - 1),
    );
    final p95Latency = latencies[p95Index];

    final precision = totalExtracted == 0 ? 0.0 : totalMatched / totalExtracted;
    final recall = totalExpected == 0 ? 0.0 : totalMatched / totalExpected;
    final f1 = (precision + recall) == 0
        ? 0.0
        : (2 * precision * recall) / (precision + recall);

    return BenchmarkMetrics(
      extractorId: extractorId,
      modelId: modelId,
      totalCases: caseResults.length,
      jsonValidRate: validJsonCount / caseResults.length,
      observationPrecision: precision,
      observationRecall: recall,
      observationF1: f1,
      valueExactMatchRate: totalMatched == 0
          ? 0.0
          : totalValueMatches / totalMatched,
      unitAccuracy: totalUnits == 0 ? 1.0 : totalUnitMatches / totalUnits,
      referenceRangeAccuracy: totalRanges == 0
          ? 1.0
          : totalRangeMatches / totalRanges,
      meanLatencyMs: meanLatency,
      p95LatencyMs: p95Latency,
      peakRamMb: peakRamMb,
      caseResults: caseResults,
    );
  }
}
