import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/data/file_local_model_manager.dart';
import 'package:open_health/features/parsing/domain/device_capability.dart';
import 'package:open_health/features/parsing/domain/local_model_models.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';

void main() {
  late Directory tempDir;
  late Directory modelsDir;
  late AppDatabase db;
  late HttpServer server;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_model_mgr_');
    modelsDir = Directory(p.join(tempDir.path, 'models'));
    final dbFile = File(p.join(tempDir.path, 'models.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'model-manager-test-key',
        runInBackground: false,
      ),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'downloads, verifies SHA-256, tracks active model, and deletes cleanly',
    () async {
      final payloadBytes = utf8.encode('GGUF_SYNTHETIC_WEIGHTS_' * 500);
      final expectedSha = sha256.convert(payloadBytes).toString();

      server.listen((request) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = payloadBytes.length;
        request.response.add(payloadBytes);
        await request.response.close();
      });

      final spec = LocalModelSpec(
        id: 'test_qwen_1_5b',
        displayName: 'Test Qwen 1.5B',
        fileName: 'test-qwen.gguf',
        downloadUrl: 'http://127.0.0.1:${server.port}/model.gguf',
        expectedSizeBytes: payloadBytes.length,
        sha256: expectedSha,
        minRamMb: 3072,
        tier: ModelRamTier.lightweight,
      );

      final manager = FileLocalModelManager(
        modelsDir: modelsDir,
        db: db,
        catalog: [spec],
      );
      addTearDown(manager.dispose);

      final progressEvents = <(int, int)>[];
      final installResult = await manager.downloadAndVerify(
        spec: spec,
        onProgress: (received, total) => progressEvents.add((received, total)),
      );

      expect(installResult, isA<Success<LocalModelInstallResult>>());
      final installed =
          (installResult as Success<LocalModelInstallResult>).value;
      expect(installed.verifiedBytes, equals(payloadBytes.length));
      expect(installed.sha256, equals(expectedSha));
      expect(progressEvents, isNotEmpty);
      expect(progressEvents.last.$1, equals(payloadBytes.length));

      final pathResult = await manager.getInstalledModelPath(spec.id);
      expect(
        (pathResult as Success<String?>).value,
        equals(installed.filePath),
      );
      expect(
        await File(installed.filePath).readAsBytes(),
        equals(payloadBytes),
      );

      await manager.setActiveModelId(spec.id);
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        equals(spec.id),
      );

      final deleted = await manager.deleteModel(spec.id);
      expect((deleted as Success<bool>).value, isTrue);
      expect(await File(installed.filePath).exists(), isFalse);
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        isNull,
      );
    },
  );

  test('rejects corrupted downloads on SHA-256 mismatch and leaves no artifacts on disk', () async {
    final corruptedBytes = utf8.encode('TAMPERED_OR_CORRUPT_WEIGHTS');
    server.listen((request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.add(corruptedBytes);
      await request.response.close();
    });

    final spec = LocalModelSpec(
      id: 'corrupt_model',
      displayName: 'Corrupt Model',
      fileName: 'corrupt.gguf',
      downloadUrl: 'http://127.0.0.1:${server.port}/corrupt.gguf',
      expectedSizeBytes: corruptedBytes.length,
      sha256: '0' * 64,
      minRamMb: 3072,
      tier: ModelRamTier.lightweight,
    );

    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [spec],
    );
    addTearDown(manager.dispose);

    final result = await manager.downloadAndVerify(spec: spec);
    expect(result, isA<Failure<LocalModelInstallResult>>());
    expect(
      (result as Failure<LocalModelInstallResult>).error,
      isA<ValidationFailure>(),
    );
    expect(await modelsDir.list().toList(), isEmpty);
  });

  test('blocks downloading or activating unsupported models by RAM or storage without hitting network', () async {
    var httpRequestCount = 0;
    final payloadBytes = utf8.encode('GGUF_LIGHTWEIGHT_WEIGHTS_' * 100);
    final lightSha = sha256.convert(payloadBytes).toString();

    server.listen((request) async {
      httpRequestCount++;
      request.response.statusCode = HttpStatus.ok;
      request.response.contentLength = payloadBytes.length;
      request.response.add(payloadBytes);
      await request.response.close();
    });

    final lightSpec = LocalModelSpec(
      id: 'qwen_light_test',
      displayName: 'Qwen 1.5B',
      fileName: 'qwen_1_5b.gguf',
      downloadUrl: 'http://127.0.0.1:${server.port}/qwen_1_5b.gguf',
      expectedSizeBytes: payloadBytes.length,
      sha256: lightSha,
      minRamMb: 4096,
      minAvailableRamMb: 1600,
      minFreeStorageMb: 2048,
      tier: ModelRamTier.lightweight,
      qualityRank: 20,
    );
    final heavySpec = LocalModelSpec(
      id: 'gemma_flagship_test',
      displayName: 'Gemma 3n Flagship',
      fileName: 'gemma.gguf',
      downloadUrl: 'http://127.0.0.1:${server.port}/gemma.gguf',
      expectedSizeBytes: payloadBytes.length,
      sha256: lightSha,
      minRamMb: 8192,
      minAvailableRamMb: 4600,
      minFreeStorageMb: 6144,
      tier: ModelRamTier.flagship,
      qualityRank: 50,
    );

    final capabilityService = _MutableCapabilityService(
      const DeviceCapability(
        totalRamMb: 2048,
        availableRamMb: 900,
        freeStorageMb: 4096,
        isLowRamDevice: true,
        platform: 'android',
      ),
    );

    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [lightSpec, heavySpec],
      capabilityService: capabilityService,
    );
    addTearDown(manager.dispose);

    final rejectedOn2Gb = await manager.downloadAndVerify(spec: lightSpec);
    expect(rejectedOn2Gb, isA<Failure<LocalModelInstallResult>>());
    expect(
      (rejectedOn2Gb as Failure<LocalModelInstallResult>).error,
      isA<ValidationFailure>(),
    );
    expect(httpRequestCount, equals(0));
    expect(await modelsDir.exists(), isFalse);

    final rejectedActivate2Gb = await manager.setActiveModelId(lightSpec.id);
    expect(rejectedActivate2Gb, isA<Failure<void>>());
    expect(
      (rejectedActivate2Gb as Failure<void>).error,
      isA<ValidationFailure>(),
    );

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 2000,
      freeStorageMb: 1024,
      platform: 'android',
    );
    final lowStorageDownload = await manager.downloadAndVerify(spec: lightSpec);
    expect(lowStorageDownload, isA<Failure<LocalModelInstallResult>>());
    expect(httpRequestCount, equals(0));

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 2000,
      freeStorageMb: 3072,
      platform: 'android',
    );
    final rejectedHeavy4Gb = await manager.downloadAndVerify(spec: heavySpec);
    expect(rejectedHeavy4Gb, isA<Failure<LocalModelInstallResult>>());
    expect(httpRequestCount, equals(0));

    final okDownload = await manager.downloadAndVerify(spec: lightSpec);
    expect(okDownload, isA<Success<LocalModelInstallResult>>());
    expect(httpRequestCount, equals(1));

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 2000,
      freeStorageMb: 512,
      platform: 'android',
    );
    final activateInstalledWithLowStorage = await manager.setActiveModelId(
      lightSpec.id,
    );
    expect(activateInstalledWithLowStorage, isA<Success<void>>());

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 1000,
      freeStorageMb: 512,
      platform: 'android',
    );
    final activateUnderRamPressure = await manager.setActiveModelId(
      lightSpec.id,
    );
    expect(activateUnderRamPressure, isA<Failure<void>>());
  });

  test('DeviceRamAdvisor selects appropriate model tier by RAM budget', () {
    expect(DeviceRamAdvisor.recommendModel(1024), isNull);
    expect(DeviceRamAdvisor.recommendModel(2048), isNull);
    expect(DeviceRamAdvisor.recommendModel(3072), isNull);
    expect(
      DeviceRamAdvisor.recommendModel(4096)?.id,
      equals('qwen2_5_1_5b_q4'),
    );
    expect(DeviceRamAdvisor.recommendModel(6144)?.id, equals('qwen2_5_3b_q4'));
    expect(
      DeviceRamAdvisor.recommendModel(8192)?.id,
      equals('gemma_3n_e4b_q4'),
    );
  });
}

class _MutableCapabilityService implements DeviceCapabilityService {
  _MutableCapabilityService(this.current);

  DeviceCapability current;

  @override
  Future<Result<DeviceCapability>> getCapabilities() async => Success(current);
}
