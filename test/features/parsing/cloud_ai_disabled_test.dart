import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:vitarca/app/app_dependencies.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/security/security_providers.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/data/http_byok_llm_client.dart';
import 'package:vitarca/features/parsing/data/parsing_providers.dart';
import 'package:vitarca/features/parsing/domain/byok_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

final matchModelProvider = Provider<Future<Object?> Function()>(
  (ref) => () async {
    final generator = await matchModel(ref);
    if (generator != null) {
      await generator(systemPrompt: 's', userPrompt: 'u', jsonSchema: '{}');
    }
    return generator;
  },
);

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late _CountingHttpClient httpClient;
  late _MemoryKeyStore keyStore;

  const doc = IngestedPdfDocument(
    fileName: 'lab.pdf',
    sha256: 'hash-cloud-off',
    sizeBytes: 256,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: 'Quest Diagnostics\nHemoglobin   14.2   g/dL   12.0 - 15.5',
        blocks: [],
        isLikelyScanned: false,
      ),
    ],
  );

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_cloud_off_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'cloud_off.db')),
        passphrase: 'cloud-off-test-key',
        runInBackground: false,
      ),
    );
    httpClient = _CountingHttpClient();
    keyStore = _MemoryKeyStore();
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('a saved API key is never used while cloud AI is disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      VitArcaProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          secureKeyStoreProvider.overrideWithValue(keyStore),
          compressionCodecProvider.overrideWithValue(
            HostZstdCompressionCodec(),
          ),
          byokLlmClientProvider.overrideWithValue(
            HttpByokLlmClient(httpClient: httpClient),
          ),
        ],
        child: const SizedBox(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SizedBox)),
    );
    final settings = container.read(byokSettingsRepositoryProvider);
    await tester.runAsync(() async {
      await settings.saveApiKey(ByokProviderType.openAiCompatible, 'sk-saved');
      await settings.saveConfig(
        ByokConfig.forProvider(
          ByokProviderType.openAiCompatible,
          isEnabled: true,
          privacyConsentAccepted: true,
        ),
      );

      final result = await container.read(parsingPipelineProvider).extract(doc);
      expect(result, isA<Success<ParsedReportDraft>>());
      expect(
        (result as Success<ParsedReportDraft>).value.strategyUsed,
        isNot(ExtractionStrategy.byokLlm),
      );

      await container.read(matchModelProvider)();
    });

    expect(httpClient.requests, isEmpty);
    final stored = await tester.runAsync(
      () => settings.readApiKey(ByokProviderType.openAiCompatible),
    );
    expect((stored as Success<String?>).value, 'sk-saved');
  });
}

class _CountingHttpClient extends http.BaseClient {
  final List<Uri> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    return http.StreamedResponse(const Stream.empty(), 500);
  }
}

class _MemoryKeyStore implements SecureKeyStore {
  final Map<String, String> entries = {};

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
