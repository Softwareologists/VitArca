import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/data/parsing_providers.dart';
import 'package:vitarca/features/parsing/domain/device_capability.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';
import 'package:vitarca/features/parsing/domain/parsing_pipeline.dart';

const _channelName = 'tech.softwareologists.vitarca/local_llm';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an import started right after the provider is read uses the restored model', () async {
    final dir = Directory.systemTemp.createTempSync('llm_restore_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/model.gguf';
    File(path).writeAsBytesSync([1]);
    final spec = LocalModelCatalog.builtIn.first;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), (
          call,
        ) async {
          switch (call.method) {
            case 'isSupported':
              return true;
            case 'generateJson':
              return '{"vendorName":"Quest","reportTitle":"CBC","observations":['
                  '{"label":"Hemoglobin","numericValue":14.1,"unit":"g/dL",'
                  '"refLow":12.0,"refHigh":17.5,"sourcePage":1,"confidence":0.95}]}';
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel(_channelName), null),
    );

    final container = ProviderContainer(
      overrides: [
        deviceCapabilityProvider.overrideWith(
          (ref) async => const Success(
            DeviceCapability(
              totalRamMb: 8192,
              availableRamMb: 4096,
              freeStorageMb: 50000,
              cpuCores: 8,
            ),
          ),
        ),
        localModelManagerProvider.overrideWith(
          (ref) async => _FakeManager(spec, path),
        ),
      ],
    );
    addTearDown(container.dispose);

    final pipeline = ParsingPipeline(
      extractors: [container.read(localLlmExtractorProvider)],
    );
    final result = await pipeline.extract(
      const IngestedPdfDocument(
        fileName: 'lab.pdf',
        sha256: 'abc',
        sizeBytes: 1,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Hemoglobin 14.1 g/dL 12.0 - 17.5',
            blocks: [],
            isLikelyScanned: false,
          ),
        ],
      ),
    );
    if (result is Failure<ParsedReportDraft>) fail(result.error.message);
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.strategyUsed, ExtractionStrategy.localLlm);
  });
}

class _FakeManager implements LocalModelManager {
  _FakeManager(this.spec, this.path);

  final LocalModelSpec spec;
  final String path;

  @override
  List<LocalModelSpec> get catalog => [spec];

  @override
  Future<Result<String?>> getActiveModelId() async => Success(spec.id);

  @override
  Future<Result<String?>> getInstalledModelPath(String modelId) async =>
      Success(path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
