import 'dart:convert';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/byok_models.dart';

class SecureByokSettingsRepository implements ByokSettingsRepository {
  SecureByokSettingsRepository({
    required this._db,
    required this._secureKeyStore,
  });

  static const String _configSyncStateKey = 'byok_llm_config';
  static const String _apiKeyPrefix = 'byok_llm_api_key_';

  final AppDatabase _db;
  final SecureKeyStore _secureKeyStore;

  ByokConfig _cachedConfig = const ByokConfig.disabled();
  bool _cachedHasKeyForActiveProvider = false;
  bool _hasLoadedConfig = false;

  @override
  bool get hasLoadedConfig => _hasLoadedConfig;

  @override
  bool get isReadyForExtraction =>
      _cachedConfig.isOptedIn &&
      (!_cachedConfig.provider.requiresApiKey ||
          _cachedHasKeyForActiveProvider);

  @override
  Future<Result<ByokConfig>> loadConfig() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_configSyncStateKey))).getSingleOrNull();

      final ByokConfig config;
      if (row == null) {
        config = const ByokConfig.disabled();
      } else {
        final Object? decoded = jsonDecode(row.value);
        if (decoded is! Map<String, Object?>) {
          return const Failure(
            StorageFailure('Stored BYOK configuration has invalid format.'),
          );
        }
        config = ByokConfig.fromJson(decoded);
      }

      _cachedConfig = config;
      await _refreshCachedKeyStatus(config.provider);
      _hasLoadedConfig = true;
      return Success(config);
    } on FormatException catch (error) {
      return Failure(
        StorageFailure(
          'Stored BYOK configuration is corrupted JSON.',
          cause: error,
        ),
      );
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to load BYOK configuration: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> saveConfig(ByokConfig config) async {
    try {
      // Never persist API keys into SQLite sync_state; keys belong exclusively in SecureKeyStore.
      final encoded = jsonEncode(config.toJson());
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _configSyncStateKey,
              value: encoded,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );

      _cachedConfig = config;
      await _refreshCachedKeyStatus(config.provider);
      _hasLoadedConfig = true;
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save BYOK configuration: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> saveApiKey(
    ByokProviderType provider,
    String apiKey,
  ) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      return const Failure(ValidationFailure('API key cannot be empty.'));
    }

    final writeResult = await _secureKeyStore.write(
      _keyName(provider),
      trimmed,
    );
    if (writeResult is Success<void> && provider == _cachedConfig.provider) {
      _cachedHasKeyForActiveProvider = true;
    }
    return writeResult;
  }

  @override
  Future<Result<String?>> readApiKey(ByokProviderType provider) async {
    final readResult = await _secureKeyStore.read(_keyName(provider));
    if (readResult is Failure<String?>) {
      return Failure(readResult.error);
    }

    final raw = (readResult as Success<String?>).value;
    final trimmed = raw?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (provider == _cachedConfig.provider) {
      _cachedHasKeyForActiveProvider = normalized != null;
    }
    return Success(normalized);
  }

  @override
  Future<Result<void>> deleteApiKey(ByokProviderType provider) async {
    final deleteResult = await _secureKeyStore.delete(_keyName(provider));
    if (deleteResult is Success<void> && provider == _cachedConfig.provider) {
      _cachedHasKeyForActiveProvider = false;
    }
    return deleteResult;
  }

  @override
  Future<Result<bool>> hasApiKey(ByokProviderType provider) async {
    final result = await readApiKey(provider);
    return result.when(
      success: (key) => Success(key != null),
      failure: Failure.new,
    );
  }

  Future<void> _refreshCachedKeyStatus(ByokProviderType provider) async {
    final keyResult = await _secureKeyStore.read(_keyName(provider));
    if (keyResult is Success<String?>) {
      final raw = keyResult.value;
      _cachedHasKeyForActiveProvider = raw != null && raw.trim().isNotEmpty;
    } else {
      _cachedHasKeyForActiveProvider = false;
    }
  }

  static String _keyName(ByokProviderType provider) =>
      '$_apiKeyPrefix${provider.wireValue}';
}
