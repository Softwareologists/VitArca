import 'dart:io';
import 'dart:math';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/utils/result.dart';

const String vaultDatabaseKeyStorageName = 'vitarca_db_key_v1';

class VaultKeyManager {
  VaultKeyManager({
    required this._keyStore,
    this._legacyFallbackFile,
    this._allowLegacyFileFallback = false,
    Random? random,
  }) : _random = random ?? Random.secure();

  final SecureKeyStore _keyStore;
  final File? _legacyFallbackFile;
  final bool _allowLegacyFileFallback;
  final Random _random;

  Future<Result<String>> getOrCreateDatabaseKey() async {
    final readResult = await _keyStore.read(vaultDatabaseKeyStorageName);
    switch (readResult) {
      case Success<String?>(value: final existing?):
        if (existing.isNotEmpty) {
          await _deleteLegacyFallbackQuietly();
          return Success(existing);
        }
        return _createOrMigrateIntoKeyStore();
      case Success<String?>(value: null):
        return _createOrMigrateIntoKeyStore();
      case Failure<String?>(error: final error):
        if (_allowLegacyFileFallback && _legacyFallbackFile != null) {
          return _readOrCreateLegacyFallback();
        }
        return Failure(error);
    }
  }

  Future<Result<String>> readDatabaseKey() async {
    final readResult = await _keyStore.read(vaultDatabaseKeyStorageName);
    switch (readResult) {
      case Success<String?>(value: final existing?):
        if (existing.isNotEmpty) {
          return Success(existing);
        }
        return const Failure(
          StorageFailure('Database encryption key is unavailable.'),
        );
      case Success<String?>(value: null):
        return const Failure(
          StorageFailure('Database encryption key is unavailable.'),
        );
      case Failure<String?>(error: final error):
        if (_allowLegacyFileFallback && _legacyFallbackFile != null) {
          final file = _legacyFallbackFile;
          try {
            if (await file.exists()) {
              final existing = (await file.readAsString()).trim();
              if (existing.isNotEmpty) {
                return Success(existing);
              }
            }
          } catch (readError) {
            return Failure(
              StorageFailure(
                'Failed to read fallback vault key storage.',
                cause: readError,
              ),
            );
          }
          return const Failure(
            StorageFailure('Database encryption key is unavailable.'),
          );
        }
        return Failure(error);
    }
  }

  Future<Result<String>> _createOrMigrateIntoKeyStore() async {
    final fallbackFile = _legacyFallbackFile;
    if (fallbackFile != null) {
      try {
        if (await fallbackFile.exists()) {
          final legacyKey = (await fallbackFile.readAsString()).trim();
          if (legacyKey.isNotEmpty) {
            final writeResult = await _keyStore.write(
              vaultDatabaseKeyStorageName,
              legacyKey,
            );
            if (writeResult is Failure<void>) {
              return Failure(writeResult.error);
            }
            await _deleteLegacyFallbackQuietly();
            return Success(legacyKey);
          }
        }
      } catch (error) {
        return Failure(
          StorageFailure(
            'Failed to migrate fallback vault key storage.',
            cause: error,
          ),
        );
      }
    }

    final generated = _generateHexKey();
    final writeResult = await _keyStore.write(
      vaultDatabaseKeyStorageName,
      generated,
    );
    if (writeResult is Failure<void>) {
      return Failure(writeResult.error);
    }
    return Success(generated);
  }

  Future<Result<String>> _readOrCreateLegacyFallback() async {
    final file = _legacyFallbackFile!;
    try {
      if (await file.exists()) {
        final existing = (await file.readAsString()).trim();
        if (existing.isNotEmpty) {
          return Success(existing);
        }
      }
      final generated = _generateHexKey();
      await file.parent.create(recursive: true);
      await file.writeAsString(generated, flush: true);
      return Success(generated);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to access fallback vault key storage.',
          cause: error,
        ),
      );
    }
  }

  Future<void> _deleteLegacyFallbackQuietly() async {
    final file = _legacyFallbackFile;
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup after keystore migration; key is already persisted safely.
    }
  }

  String _generateHexKey() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
