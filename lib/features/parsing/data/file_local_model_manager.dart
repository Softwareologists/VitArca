import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/device_capability.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';
import 'package:vitarca/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:path/path.dart' as p;

class FileLocalModelManager implements LocalModelManager {
  FileLocalModelManager({
    required this._modelsDir,
    required this._db,
    http.Client? httpClient,
    List<LocalModelSpec>? catalog,
    this._capabilityService,
    this._compatibilityEvaluator = const ModelCompatibilityEvaluator(),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _catalog = catalog ?? LocalModelCatalog.builtIn;

  static const String _activeModelKey = 'active_local_model_id';

  final Directory _modelsDir;
  final AppDatabase _db;
  final http.Client _httpClient;
  final bool _ownsClient;
  final List<LocalModelSpec> _catalog;
  final DeviceCapabilityService? _capabilityService;
  final ModelCompatibilityEvaluator _compatibilityEvaluator;

  @override
  List<LocalModelSpec> get catalog => _catalog;

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  @override
  Future<Result<String?>> getActiveModelId() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_activeModelKey))).getSingleOrNull();
      return Success(row?.value);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read active local model: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> setActiveModelId(String? modelId) async {
    try {
      if (modelId == null) {
        await (_db.delete(
          _db.syncState,
        )..where((s) => s.key.equals(_activeModelKey))).go();
        return const Success(null);
      }

      final spec = _findSpec(modelId);
      if (spec == null) {
        return Failure(ValidationFailure('Unknown model id: $modelId'));
      }

      final capabilityFailure = await _checkCompatibility(
        spec: spec,
        checkStorageWhenNotInstalled: true,
      );
      if (capabilityFailure != null) {
        return Failure(capabilityFailure);
      }

      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _activeModelKey,
              value: modelId,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to set active local model: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String?>> getInstalledModelPath(String modelId) async {
    final spec = _findSpec(modelId);
    if (spec == null) {
      return Failure(ValidationFailure('Unknown model id: $modelId'));
    }
    final file = File(p.join(_modelsDir.path, spec.fileName));
    if (await file.exists()) {
      return Success(file.path);
    }
    return const Success(null);
  }

  @override
  Future<Result<LocalModelInstallResult>> downloadAndVerify({
    required LocalModelSpec spec,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final capabilityFailure = await _checkCompatibility(
      spec: spec,
      checkStorageWhenNotInstalled: false,
    );
    if (capabilityFailure != null) {
      return Failure(capabilityFailure);
    }

    final finalFile = File(p.join(_modelsDir.path, spec.fileName));
    final partFile = File('${finalFile.path}.part');
    IOSink? fileSink;
    try {
      await _modelsDir.create(recursive: true);
      if (await partFile.exists()) {
        await partFile.delete();
      }
      final request = http.Request('GET', Uri.parse(spec.downloadUrl));
      final response = await _httpClient.send(request);
      if (response.statusCode != 200) {
        try {
          await response.stream.drain<void>();
        } catch (_) {}
        return Failure(
          NetworkFailure(
            'Model download failed with HTTP ${response.statusCode}.',
          ),
        );
      }

      final totalBytes = response.contentLength ?? spec.expectedSizeBytes;
      final digestSink = _DigestAccumulator();
      final hashInput = sha256.startChunkedConversion(digestSink);
      fileSink = partFile.openWrite();

      var receivedBytes = 0;
      await for (final chunk in response.stream) {
        fileSink.add(chunk);
        hashInput.add(chunk);
        receivedBytes += chunk.length;
        onProgress?.call(receivedBytes, totalBytes);
      }
      await fileSink.flush();
      await fileSink.close();
      fileSink = null;
      hashInput.close();

      final actualSha = digestSink.digest.toString().toLowerCase();
      if (actualSha != spec.sha256.toLowerCase()) {
        if (await partFile.exists()) await partFile.delete();
        return Failure(
          ValidationFailure(
            'Model SHA-256 mismatch: expected ${spec.sha256}, got $actualSha.',
          ),
        );
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);

      return Success(
        LocalModelInstallResult(
          modelId: spec.id,
          filePath: finalFile.path,
          verifiedBytes: receivedBytes,
          sha256: actualSha,
        ),
      );
    } catch (error) {
      try {
        await fileSink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
      return Failure(
        NetworkFailure(
          'Failed to download model ${spec.id}: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<bool>> deleteModel(String modelId) async {
    final spec = _findSpec(modelId);
    if (spec == null) {
      return Failure(ValidationFailure('Unknown model id: $modelId'));
    }

    try {
      var deleted = false;
      final file = File(p.join(_modelsDir.path, spec.fileName));
      if (await file.exists()) {
        await file.delete();
        deleted = true;
      }
      final partFile = File('${file.path}.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final activeResult = await getActiveModelId();
      if (activeResult is Success<String?> && activeResult.value == modelId) {
        await setActiveModelId(null);
      }
      return Success(deleted);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete model $modelId: $error', cause: error),
      );
    }
  }

  LocalModelSpec? _findSpec(String modelId) {
    for (final item in _catalog) {
      if (item.id == modelId) return item;
    }
    return null;
  }

  Future<AppFailure?> _checkCompatibility({
    required LocalModelSpec spec,
    required bool checkStorageWhenNotInstalled,
  }) async {
    final capabilityService = _capabilityService;
    if (capabilityService == null) return null;

    final capabilityResult = await capabilityService.getCapabilities();
    if (capabilityResult is Failure<DeviceCapability>) {
      return capabilityResult.error;
    }
    final capability = (capabilityResult as Success<DeviceCapability>).value;
    final isAlreadyInstalled = checkStorageWhenNotInstalled
        ? await File(p.join(_modelsDir.path, spec.fileName)).exists()
        : false;

    final assessment = _compatibilityEvaluator.evaluateModel(
      spec: spec,
      capability: capability,
      catalog: _catalog,
      isAlreadyInstalled: isAlreadyInstalled,
    );
    if (assessment.isUnsupported) {
      return ValidationFailure(
        assessment.reasonMessage ??
            'Model ${spec.id} cannot safely run on this device.',
      );
    }
    return null;
  }
}

class _DigestAccumulator implements Sink<Digest> {
  Digest? _digest;

  Digest get digest {
    final value = _digest;
    if (value == null) {
      throw StateError('SHA-256 digest was not finalized.');
    }
    return value;
  }

  @override
  void add(Digest data) {
    _digest = data;
  }

  @override
  void close() {}
}
