import 'dart:convert';
import 'dart:io';

import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/features/parsing/domain/extraction_benchmark.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';

Future<void> main(List<String> args) async {
  final corpusPath =
      _readArg(args, '--corpus') ??
      'tool/benchmark/corpus/public_anonymized_lab_reports.json';
  final endpoint = _readArg(args, '--endpoint');
  final modelId = _readArg(args, '--model') ?? 'local_llama_cpp';

  final corpusFile = File(corpusPath);
  if (!await corpusFile.exists()) {
    stderr.writeln('Corpus file not found: $corpusPath');
    exitCode = 2;
    return;
  }

  final cases = BenchmarkCorpusParser.parseJson(
    await corpusFile.readAsString(),
  );
  final normalizer = MetricNormalizer();
  final evaluator = ExtractionBenchmarkEvaluator(normalizer);
  final heuristic = HeuristicReportExtractor(normalizer);

  final results = <BenchmarkMetrics>[];
  results.add(
    await evaluator.evaluateExtractor(
      extractor: heuristic,
      cases: cases,
      modelId: 'heuristic_baseline',
      samplePeakRamMb: () => ProcessInfo.currentRss / (1024 * 1024),
    ),
  );

  if (endpoint != null && endpoint.isNotEmpty) {
    final outputs = await _runOpenAiCompatibleEndpoint(
      endpoint: endpoint,
      modelId: modelId,
      cases: cases,
    );
    results.add(
      evaluator.evaluateRawLlmOutputs(
        extractorId: 'local_llm_http',
        modelId: modelId,
        cases: cases,
        outputsByCaseId: outputs,
      ),
    );
  }

  stdout.writeln(
    '| Extractor / Model | Cases | JSON Valid | Precision | Recall | F1 | Value Match | Unit Acc | Range Acc | Mean ms | P95 ms | RSS MB |',
  );
  stdout.writeln(
    '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
  );
  for (final m in results) {
    stdout.writeln(
      '| ${m.modelId ?? m.extractorId} | ${m.totalCases} | '
      '${_pct(m.jsonValidRate)} | ${_pct(m.observationPrecision)} | '
      '${_pct(m.observationRecall)} | ${_pct(m.observationF1)} | '
      '${_pct(m.valueExactMatchRate)} | ${_pct(m.unitAccuracy)} | '
      '${_pct(m.referenceRangeAccuracy)} | '
      '${m.meanLatencyMs.toStringAsFixed(2)} | ${m.p95LatencyMs.toStringAsFixed(2)} | '
      '${m.peakRamMb.toStringAsFixed(1)} |',
    );
  }

  stdout.writeln('');
  stdout.writeln('Per-case breakdown (${results.first.modelId}):');
  for (final c in results.first.caseResults) {
    stdout.writeln(
      '- ${c.caseId}: matched=${c.matchedObservations}/${c.expectedObservations} '
      'extracted=${c.extractedObservations} values=${c.valueExactMatches} '
      'units=${c.unitMatches}/${c.unitTotal} ranges=${c.rangeMatches}/${c.rangeTotal} '
      'latency=${c.latencyMs.toStringAsFixed(2)}ms',
    );
  }
}

Future<Map<String, ({String rawOutput, double latencyMs, double peakRamMb})>>
_runOpenAiCompatibleEndpoint({
  required String endpoint,
  required String modelId,
  required List<BenchmarkLabReportCase> cases,
}) async {
  final client = HttpClient();
  final outputs =
      <String, ({String rawOutput, double latencyMs, double peakRamMb})>{};

  try {
    final uri = Uri.parse(endpoint);
    for (final testCase in cases) {
      final sw = Stopwatch()..start();
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'model': modelId,
          'temperature': 0.0,
          'messages': [
            {'role': 'system', 'content': LlmExtractionJsonParser.systemPrompt},
            {
              'role': 'user',
              'content': LlmExtractionJsonParser.buildUserPrompt(
                testCase.document,
              ),
            },
          ],
        }),
      );
      final resp = await req.close();
      final body = await utf8.decoder.bind(resp).join();
      sw.stop();

      var content = '';
      try {
        final parsed = jsonDecode(body);
        if (parsed is Map<Object?, Object?>) {
          final choices = parsed['choices'];
          if (choices is List<Object?> && choices.isNotEmpty) {
            final first = choices.first;
            if (first is Map<Object?, Object?>) {
              final message = first['message'];
              if (message is Map<Object?, Object?> &&
                  message['content'] is String) {
                content = message['content'] as String;
              }
            }
          }
        }
      } on FormatException {
        content = body;
      }

      outputs[testCase.id] = (
        rawOutput: content,
        latencyMs: sw.elapsedMicroseconds / 1000.0,
        peakRamMb: ProcessInfo.currentRss / (1024 * 1024),
      );
    }
  } finally {
    client.close(force: true);
  }

  return outputs;
}

String? _readArg(List<String> args, String name) {
  for (var i = 0; i < args.length - 1; i++) {
    if (args[i] == name) return args[i + 1];
  }
  return null;
}

String _pct(double v) => '${(v * 100).toStringAsFixed(1)}%';
