import 'dart:convert';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/security/pin_crypto.dart';
import 'package:open_health/core/security/secure_key_store.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/security/domain/app_lock_models.dart';
import 'package:open_health/features/security/domain/app_lock_repository.dart';

class SecureAppLockRepository implements AppLockRepository {
  SecureAppLockRepository(this._keyStore);

  static const String configStorageKey = 'openhealth_app_lock_config_v1';
  static const String pinEnvelopeStorageKey = 'openhealth_pin_envelope_v1';

  final SecureKeyStore _keyStore;

  @override
  Future<Result<AppLockConfig>> loadConfig() async {
    final readResult = await _keyStore.read(configStorageKey);
    return switch (readResult) {
      Failure<String?>(error: final error) => Failure(error),
      Success<String?>(value: null) => const Success(AppLockConfig()),
      Success<String?>(value: final raw?) => _decodeConfig(raw),
    };
  }

  @override
  Future<Result<void>> saveConfig(AppLockConfig config) {
    return _keyStore.write(configStorageKey, jsonEncode(config.toJson()));
  }

  @override
  Future<Result<PinEnvelope?>> loadPinEnvelope() async {
    final readResult = await _keyStore.read(pinEnvelopeStorageKey);
    return switch (readResult) {
      Failure<String?>(error: final error) => Failure(error),
      Success<String?>(value: null) => const Success(null),
      Success<String?>(value: final raw?) => _decodeEnvelope(raw),
    };
  }

  @override
  Future<Result<void>> savePinEnvelope(PinEnvelope envelope) {
    return _keyStore.write(
      pinEnvelopeStorageKey,
      jsonEncode(envelope.toJson()),
    );
  }

  @override
  Future<Result<void>> deletePinEnvelope() {
    return _keyStore.delete(pinEnvelopeStorageKey);
  }

  Result<AppLockConfig> _decodeConfig(String raw) {
    if (raw.trim().isEmpty) {
      return const Success(AppLockConfig());
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return const Failure(
          StorageFailure('Stored app lock configuration is corrupted.'),
        );
      }
      return Success(AppLockConfig.fromJson(decoded));
    } on FormatException catch (error) {
      return Failure(
        StorageFailure(
          'Stored app lock configuration is malformed.',
          cause: error,
        ),
      );
    }
  }

  Result<PinEnvelope?> _decodeEnvelope(String raw) {
    if (raw.trim().isEmpty) {
      return const Success(null);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return const Failure(
          StorageFailure('Stored PIN envelope is corrupted.'),
        );
      }
      return Success(PinEnvelope.fromJson(decoded));
    } on FormatException catch (error) {
      return Failure(
        StorageFailure('Stored PIN envelope is malformed.', cause: error),
      );
    }
  }
}
