import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/security/secure_key_store.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/data/http_byok_llm_client.dart';
import 'package:open_health/features/parsing/data/secure_byok_settings_repository.dart';
import 'package:open_health/features/parsing/domain/byok_config_service.dart';
import 'package:open_health/features/parsing/domain/byok_llm_extractor.dart';
import 'package:open_health/features/parsing/domain/byok_models.dart';
import 'package:open_health/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/parsing_pipeline.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late _InMemorySecureKeyStore keyStore;
  late SecureByokSettingsRepository settingsRepo;
  late HttpByokLlmClient client;
  late ByokConfigService configService;
  late MetricNormalizer normalizer;
  late LlmExtractionJsonParser jsonParser;
  late ExtractionHybridAuditor hybridAuditor;
  late ByokLlmExtractor extractor;
  late HttpServer server;
  late List<_RecordedHttpRequest> recordedRequests;

  const sampleDoc = IngestedPdfDocument(
    fileName: 'lab_panel.pdf',
    sha256: 'hash-byok-1',
    sizeBytes: 512,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: 'Quest Diagnostics\nFBS   105   mg/dL   70 - 99\nHemoglobin   14.2   g/dL   12.0 - 15.5',
        blocks: [],
        isLikelyScanned: false,
      ),
    ],
  );

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_byok_test_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'byok.db')),
        passphrase: 'byok-test-db-passphrase',
        runInBackground: false,
      ),
    );
    keyStore = _InMemorySecureKeyStore();
    settingsRepo = SecureByokSettingsRepository(
      db: db,
      secureKeyStore: keyStore,
    );
    client = HttpByokLlmClient();
    configService = ByokConfigService(
      settingsRepository: settingsRepo,
      client: client,
    );
    normalizer = MetricNormalizer();
    jsonParser = LlmExtractionJsonParser(normalizer);
    hybridAuditor = ExtractionHybridAuditor(
      normalizer: normalizer,
      heuristicExtractor: HeuristicReportExtractor(normalizer),
    );
    extractor = ByokLlmExtractor(
      client: client,
      settingsRepository: settingsRepo,
      jsonParser: jsonParser,
      hybridAuditor: hybridAuditor,
    );

    recordedRequests = <_RecordedHttpRequest>[];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    client.dispose();
    await server.close(force: true);
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  String serverUrl([String suffix = '']) =>
      'http://127.0.0.1:${server.port}$suffix';

  test('makes zero network calls when disabled, missing privacy consent, or missing API key', () async {
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
    });

    final loadedDefault = await configService.loadConfig();
    expect(loadedDefault, isA<Success<ByokConfig>>());
    expect((loadedDefault as Success<ByokConfig>).value.isEnabled, isFalse);
    expect(extractor.isAvailable, isFalse);

    final directDisabled = await extractor.extract(sampleDoc);
    expect(directDisabled, isA<Failure<ParsedReportDraft>>());
    expect(
      (directDisabled as Failure<ParsedReportDraft>).error,
      isA<ValidationFailure>(),
    );

    final pipeline = ParsingPipeline(
      extractors: [extractor, HeuristicReportExtractor(normalizer)],
    );
    final pipelineResult = await pipeline.extract(sampleDoc);
    expect(pipelineResult, isA<Success<ParsedReportDraft>>());
    expect(
      (pipelineResult as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );
    expect(recordedRequests, isEmpty);

    final noConsentSave = await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: false,
        baseUrl: serverUrl('/v1'),
      ),
      apiKey: 'sk-test-123',
    );
    expect(noConsentSave, isA<Failure<void>>());
    expect((noConsentSave as Failure<void>).error, isA<ValidationFailure>());

    final noConsentTest = await configService.testConnection(
      configOverride: ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: false,
        baseUrl: serverUrl('/v1'),
      ),
      apiKeyOverride: 'sk-test-123',
    );
    expect(noConsentTest, isA<Failure<ByokConnectionTestResult>>());
    expect(recordedRequests, isEmpty);

    final missingKeySave = await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1'),
      ),
    );
    expect(missingKeySave, isA<Failure<void>>());
    expect((missingKeySave as Failure<void>).error, isA<ValidationFailure>());

    await settingsRepo.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1'),
      ),
    );
    final missingKeyExtract = await extractor.extract(sampleDoc);
    expect(missingKeyExtract, isA<Failure<ParsedReportDraft>>());
    expect(
      (missingKeyExtract as Failure<ParsedReportDraft>).error,
      isA<ValidationFailure>(),
    );
    expect(recordedRequests, isEmpty);
  });

  test('separates API keys into SecureKeyStore and never stores secrets in sync_state', () async {
    const secretKey = 'sk-super-secret-do-not-put-in-sqlite';
    final config = ByokConfig.forProvider(
      ByokProviderType.openAiCompatible,
      isEnabled: true,
      privacyConsentAccepted: true,
      baseUrl: serverUrl('/v1'),
      model: 'gpt-4o-mini',
    );

    final saveResult = await configService.saveConfig(
      config,
      apiKey: secretKey,
    );
    expect(saveResult, isA<Success<void>>());

    final syncRows = await db.select(db.syncState).get();
    expect(syncRows, hasLength(1));
    expect(syncRows.single.key, equals('byok_llm_config'));
    expect(syncRows.single.value, isNot(contains(secretKey)));
    expect(syncRows.single.value, contains('gpt-4o-mini'));
    expect(keyStore.entries.values, contains(secretKey));

    final freshRepo = SecureByokSettingsRepository(
      db: db,
      secureKeyStore: keyStore,
    );
    expect(freshRepo.isReadyForExtraction, isFalse);
    final loaded = await freshRepo.loadConfig();
    expect(loaded, isA<Success<ByokConfig>>());
    expect((loaded as Success<ByokConfig>).value, equals(config));
    expect(freshRepo.isReadyForExtraction, isTrue);
    expect(
      (await freshRepo.readApiKey(ByokProviderType.openAiCompatible))
          .valueOrNull,
      equals(secretKey),
    );
  });

  test('formats OpenAI-compatible requests and parses normalized observations with causal range fallback', () async {
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'id': 'chatcmpl-1',
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': jsonEncode({
                    'vendorName': 'Quest Diagnostics',
                    'reportTitle': 'Metabolic & CBC',
                    'reportDate': '2026-11-02',
                    'observations': [
                      {
                        'label': 'FBS',
                        'numericValue': 105,
                        'unit': 'mg/dl',
                        'rawReferenceText': '70 - 99',
                        'refLow': null,
                        'refHigh': null,
                        'confidence': 0.95,
                      },
                      {
                        'label': 'Hemoglobin',
                        'numericValue': 14.2,
                        'unit': 'g/dL',
                        'refLow': 12.0,
                        'refHigh': 15.5,
                        'confidence': 0.93,
                      },
                    ],
                  }),
                },
              },
            ],
          }),
        );
      await request.response.close();
    });

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1'),
        model: 'gpt-4o-mini',
      ),
      apiKey: 'sk-openai-test-key',
    );

    expect(extractor.isAvailable, isTrue);
    final result = await extractor.extract(sampleDoc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(draft.strategyUsed, equals(ExtractionStrategy.byokLlm));
    expect(draft.vendorName, equals('Quest Diagnostics'));
    expect(draft.reportDate, equals(DateTime.utc(2026, 11, 2)));
    expect(draft.observations, hasLength(2));

    final glucose = draft.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.numericValue, equals(105));
    expect(glucose.unit, equals('mg/dL'));
    expect(glucose.refLow, equals(70));
    expect(glucose.refHigh, equals(99));

    expect(recordedRequests, hasLength(1));
    final req = recordedRequests.single;
    expect(req.method, equals('POST'));
    expect(req.uri.path, equals('/v1/chat/completions'));
    expect(req.headers['authorization'], equals('Bearer sk-openai-test-key'));
    expect(req.jsonBody['model'], equals('gpt-4o-mini'));
    expect(req.jsonBody['response_format'], equals({'type': 'json_object'}));
    expect(req.jsonBody['messages'], hasLength(2));
  });

  test('formats Gemini requests with x-goog-api-key header (never query param) and recovers fenced JSON', () async {
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': '''
Here is the JSON output:
```json
{
  "vendorName": "Quest Diagnostics",
  "reportTitle": "Lab Panel",
  "observations": [
    {
      "label": "FBS",
      "numericValue": 105,
      "unit": "mg/dL",
      "refLow": 70,
      "refHigh": 99
    },
    {
      "label": "Hemoglobin",
      "numericValue": 14.2,
      "unit": "g/dL",
      "refLow": 12.0,
      "refHigh": 15.5
    }
  ]
}
```
''',
                    },
                  ],
                },
              },
            ],
          }),
        );
      await request.response.close();
    });

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.gemini,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1beta'),
        model: 'gemini-2.5-flash',
      ),
      apiKey: 'AIza-gemini-secret-key',
    );

    final result = await extractor.extract(sampleDoc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.strategyUsed, equals(ExtractionStrategy.byokLlm));
    expect(draft.observations, hasLength(2));

    expect(recordedRequests, hasLength(1));
    final req = recordedRequests.single;
    expect(
      req.uri.path,
      equals('/v1beta/models/gemini-2.5-flash:generateContent'),
    );
    expect(req.uri.queryParameters, isEmpty);
    expect(req.headers['x-goog-api-key'], equals('AIza-gemini-secret-key'));
    expect(req.jsonBody['systemInstruction'], isA<Map<String, Object?>>());
    final genConfig = req.jsonBody['generationConfig']! as Map<String, Object?>;
    expect(genConfig['responseMimeType'], equals('application/json'));
  });

  test('formats local Ollama requests without API key and sends Bearer header only if configured', () async {
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'model': 'qwen2.5:3b',
            'message': {
              'role': 'assistant',
              'content': jsonEncode({
                'vendorName': 'Quest Diagnostics',
                'reportTitle': 'Lab Panel',
                'observations': [
                  {
                    'label': 'FBS',
                    'numericValue': 105,
                    'unit': 'mg/dL',
                    'refLow': 70,
                    'refHigh': 99,
                  },
                  {
                    'label': 'Hemoglobin',
                    'numericValue': 14.2,
                    'unit': 'g/dL',
                    'refLow': 12.0,
                    'refHigh': 15.5,
                  },
                ],
              }),
            },
            'done': true,
          }),
        );
      await request.response.close();
    });

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.ollama,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl(),
        model: 'qwen2.5:3b',
      ),
    );

    expect(extractor.isAvailable, isTrue);
    final withoutKey = await extractor.extract(sampleDoc);
    expect(withoutKey, isA<Success<ParsedReportDraft>>());

    expect(recordedRequests, hasLength(1));
    final unauthReq = recordedRequests.first;
    expect(unauthReq.uri.path, equals('/api/chat'));
    expect(unauthReq.headers.containsKey('authorization'), isFalse);
    expect(unauthReq.jsonBody['stream'], isFalse);
    expect(unauthReq.jsonBody['format'], equals('json'));

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.ollama,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl(),
        model: 'qwen2.5:3b',
      ),
      apiKey: 'ollama-proxy-token',
    );
    final withKey = await extractor.extract(sampleDoc);
    expect(withKey, isA<Success<ParsedReportDraft>>());
    expect(recordedRequests, hasLength(2));
    expect(
      recordedRequests[1].headers['authorization'],
      equals('Bearer ollama-proxy-token'),
    );
  });

  test('maps HTTP 401 to AuthFailure without leaking API key and maps 429 and timeouts to NetworkFailure', () async {
    var mode = '401';
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      if (mode == '401') {
        request.response
          ..statusCode = HttpStatus.unauthorized
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'error': {
                'message': 'Invalid API key sk-secret-leak-check provided.',
              },
            }),
          );
        await request.response.close();
      } else if (mode == '429') {
        request.response
          ..statusCode = HttpStatus.tooManyRequests
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'Rate limit exceeded'}));
        await request.response.close();
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
      }
    });

    const multiPageDoc = IngestedPdfDocument(
      fileName: 'multi.pdf',
      sha256: 'hash-multi',
      sizeBytes: 600,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Hemoglobin 14.1 g/dL 12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose 95 mg/dL 70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1'),
        timeout: const Duration(milliseconds: 120),
      ),
      apiKey: 'sk-secret-leak-check',
    );

    final authFail = await extractor.extract(multiPageDoc);
    expect(authFail, isA<Failure<ParsedReportDraft>>());
    final authError = (authFail as Failure<ParsedReportDraft>).error;
    expect(authError, isA<AuthFailure>());
    expect(authError.message, isNot(contains('sk-secret-leak-check')));
    expect(authError.message, contains('[REDACTED]'));
    expect(recordedRequests, hasLength(1));

    mode = '429';
    final rateFail = await extractor.extract(multiPageDoc);
    expect(rateFail, isA<Failure<ParsedReportDraft>>());
    expect(
      (rateFail as Failure<ParsedReportDraft>).error,
      isA<NetworkFailure>(),
    );
    expect(recordedRequests, hasLength(2));

    mode = 'timeout';
    final timeoutFail = await extractor.extract(multiPageDoc);
    expect(timeoutFail, isA<Failure<ParsedReportDraft>>());
    final timeoutError = (timeoutFail as Failure<ParsedReportDraft>).error;
    expect(timeoutError, isA<NetworkFailure>());
    expect(timeoutError.message, contains('timed out'));
    expect(recordedRequests, hasLength(3));
  });

  test(
    'tests provider connections and reports latency or auth failures',
    () async {
      var rejectAuth = false;
      server.listen((request) async {
        recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
        if (rejectAuth) {
          request.response
            ..statusCode = HttpStatus.forbidden
            ..write('{"error":{"message":"Permission denied"}}');
          await request.response.close();
          return;
        }
        if (request.uri.path.endsWith('/chat/completions')) {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': '{"status":"ok"}'},
                  },
                ],
              }),
            );
        } else if (request.uri.path.endsWith(':generateContent')) {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': '{"status":"ok"}'},
                      ],
                    },
                  },
                ],
              }),
            );
        } else {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(
              jsonEncode({
                'message': {'content': '{"status":"ok"}'},
              }),
            );
        }
        await request.response.close();
      });

      final openAiTest = await configService.testConnection(
        configOverride: ByokConfig.forProvider(
          ByokProviderType.openAiCompatible,
          privacyConsentAccepted: true,
          baseUrl: serverUrl('/v1'),
          model: 'gpt-4o-mini',
        ),
        apiKeyOverride: 'sk-conn-1',
      );
      expect(openAiTest, isA<Success<ByokConnectionTestResult>>());
      final openAiRes = (openAiTest as Success<ByokConnectionTestResult>).value;
      expect(openAiRes.endpoint, endsWith('/v1/chat/completions'));
      expect(openAiRes.latencyMs, greaterThanOrEqualTo(0));
      expect(openAiRes.replyPreview, contains('ok'));

      final geminiTest = await configService.testConnection(
        configOverride: ByokConfig.forProvider(
          ByokProviderType.gemini,
          privacyConsentAccepted: true,
          baseUrl: serverUrl('/v1beta'),
          model: 'gemini-2.5-flash',
        ),
        apiKeyOverride: 'AIza-conn-2',
      );
      expect(geminiTest, isA<Success<ByokConnectionTestResult>>());
      expect(
        (geminiTest as Success<ByokConnectionTestResult>).value.endpoint,
        endsWith('/v1beta/models/gemini-2.5-flash:generateContent'),
      );

      final ollamaTest = await configService.testConnection(
        configOverride: ByokConfig.forProvider(
          ByokProviderType.ollama,
          privacyConsentAccepted: true,
          baseUrl: serverUrl(),
          model: 'qwen2.5:3b',
        ),
      );
      expect(ollamaTest, isA<Success<ByokConnectionTestResult>>());
      expect(
        (ollamaTest as Success<ByokConnectionTestResult>).value.endpoint,
        endsWith('/api/chat'),
      );

      rejectAuth = true;
      final failedTest = await configService.testConnection(
        configOverride: ByokConfig.forProvider(
          ByokProviderType.gemini,
          privacyConsentAccepted: true,
          baseUrl: serverUrl('/v1beta'),
        ),
        apiKeyOverride: 'AIza-bad',
      );
      expect(failedTest, isA<Failure<ByokConnectionTestResult>>());
      expect(
        (failedTest as Failure<ByokConnectionTestResult>).error,
        isA<AuthFailure>(),
      );
    },
  );

  test('extracts multi-page reports, recovers with sticky chunks, and falls back in ParsingPipeline', () async {
    final denseRows = List<String>.generate(
      24,
      (i) => 'Metric${i + 1}   ${50 + i}   mg/dL   40 - 100',
    );
    final denseDoc = IngestedPdfDocument(
      fileName: 'dense_multi.pdf',
      sha256: 'hash-dense-byok',
      sizeBytes: 2048,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: [
            'Metro Lab',
            'Test   Result   Units   Reference Range',
            ...denseRows,
          ].join('\n'),
          blocks: const [],
          isLikelyScanned: false,
        ),
        const IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose   94   mg/dL   70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    var callIndex = 0;
    var failAll = false;
    server.listen((request) async {
      recordedRequests.add(await _RecordedHttpRequest.fromHttp(request));
      if (failAll) {
        request.response
          ..statusCode = HttpStatus.serviceUnavailable
          ..write('{"error":"upstream down"}');
        await request.response.close();
        return;
      }
      callIndex++;
      final String content;
      if (callIndex == 1) {
        content = '{"vendorName":"Metro Lab","observations":[';
      } else if (callIndex == 2) {
        content = jsonEncode({
          'vendorName': 'Metro Lab',
          'reportTitle': 'Dense Panel',
          'observations': [
            {
              'label': 'Hemoglobin',
              'numericValue': 14.0,
              'unit': 'g/dL',
              'refLow': 12.0,
              'refHigh': 16.0,
            },
          ],
        });
      } else if (callIndex == 3) {
        content = jsonEncode({
          'vendorName': 'Metro Lab',
          'reportTitle': 'Dense Panel',
          'observations': [
            {
              'label': 'Creatinine',
              'numericValue': 0.9,
              'unit': 'mg/dL',
              'refLow': 0.6,
              'refHigh': 1.2,
            },
          ],
        });
      } else {
        content = jsonEncode({
          'vendorName': 'Metro Lab',
          'observations': [
            {
              'label': 'Fasting Glucose',
              'numericValue': 94,
              'unit': 'mg/dL',
              'refLow': 70,
              'refHigh': 99,
            },
          ],
        });
      }
      request.response
        ..statusCode = HttpStatus.ok
        ..write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': content},
              },
            ],
          }),
        );
      await request.response.close();
    });

    await configService.saveConfig(
      ByokConfig.forProvider(
        ByokProviderType.openAiCompatible,
        isEnabled: true,
        privacyConsentAccepted: true,
        baseUrl: serverUrl('/v1'),
      ),
      apiKey: 'sk-chunk-test',
    );

    final multiResult = await extractor.extract(denseDoc);
    expect(multiResult, isA<Success<ParsedReportDraft>>());
    final draft = (multiResult as Success<ParsedReportDraft>).value;
    expect(recordedRequests, hasLength(4));
    expect(draft.observations.any((o) => o.sourcePage == 1), isTrue);
    expect(draft.observations.any((o) => o.sourcePage == 2), isTrue);

    failAll = true;
    final pipeline = ParsingPipeline(
      extractors: [extractor, HeuristicReportExtractor(normalizer)],
    );
    final fallbackResult = await pipeline.extract(sampleDoc);
    expect(fallbackResult, isA<Success<ParsedReportDraft>>());
    final fallbackDraft = (fallbackResult as Success<ParsedReportDraft>).value;
    expect(fallbackDraft.strategyUsed, equals(ExtractionStrategy.heuristic));
    expect(fallbackDraft.warnings.join(' '), contains('byok_llm failed'));
  });
}

class _InMemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> entries = <String, String>{};

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(entries.containsKey(key));

  @override
  Future<Result<void>> delete(String key) async {
    entries.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<String?>> read(String key) async => Success(entries[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    entries[key] = value;
    return const Success(null);
  }
}

class _RecordedHttpRequest {
  const _RecordedHttpRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.rawBody,
    required this.jsonBody,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String rawBody;
  final Map<String, Object?> jsonBody;

  static Future<_RecordedHttpRequest> fromHttp(HttpRequest request) async {
    final bodyBytes = await request.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    final rawBody = utf8.decode(bodyBytes);
    final headers = <String, String>{};
    request.headers.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(',');
    });
    final Object? decoded = rawBody.trim().isEmpty ? null : jsonDecode(rawBody);
    final jsonMap = decoded is Map<String, Object?>
        ? decoded
        : const <String, Object?>{};
    return _RecordedHttpRequest(
      method: request.method,
      uri: request.uri,
      headers: headers,
      rawBody: rawBody,
      jsonBody: jsonMap,
    );
  }
}

extension<T> on Result<T> {
  T? get valueOrNull => this is Success<T> ? (this as Success<T>).value : null;
}
