import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/biometric_auth_client.dart';
import 'package:vitarca/core/security/method_channel_biometric_auth_client.dart';
import 'package:vitarca/core/security/pin_crypto.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/security/vault_key_manager.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VaultKeyManager', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('vitarca_vkm_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'generates, persists, and reads database key via SecureKeyStore',
      () async {
        final keyStore = _InMemorySecureKeyStore();
        final manager = VaultKeyManager(keyStore: keyStore);

        final created = await manager.getOrCreateDatabaseKey();
        expect(created, isA<Success<String>>());
        final key = (created as Success<String>).value;
        expect(key.length, 64);

        final read = await manager.readDatabaseKey();
        expect((read as Success<String>).value, equals(key));

        final second = await manager.getOrCreateDatabaseKey();
        expect((second as Success<String>).value, equals(key));
      },
    );

    test(
      'migrates legacy .vault_key into SecureKeyStore and deletes legacy file',
      () async {
        final keyStore = _InMemorySecureKeyStore();
        final legacyFile = File(p.join(tempDir.path, '.vault_key'));
        await legacyFile.writeAsString('legacy-hex-key-1234\n');

        final manager = VaultKeyManager(
          keyStore: keyStore,
          legacyFallbackFile: legacyFile,
        );

        final result = await manager.getOrCreateDatabaseKey();
        expect(
          (result as Success<String>).value,
          equals('legacy-hex-key-1234'),
        );
        expect(await legacyFile.exists(), isFalse);
        expect(
          (await keyStore.read(
            vaultDatabaseKeyStorageName,
          ) as Success<String?>).value,
          equals('legacy-hex-key-1234'),
        );
      },
    );

    test(
      'returns PlatformFailure when keystore fails and fallback is disabled',
      () async {
        final keyStore = _FailingSecureKeyStore();
        final legacyFile = File(p.join(tempDir.path, '.vault_key'));
        final manager = VaultKeyManager(
          keyStore: keyStore,
          legacyFallbackFile: legacyFile,
          allowLegacyFileFallback: false,
        );

        final result = await manager.getOrCreateDatabaseKey();
        expect(result, isA<Failure<String>>());
        expect((result as Failure<String>).error, isA<PlatformFailure>());
        expect(await legacyFile.exists(), isFalse);
      },
    );
  });

  group('PinCrypto', () {
    test('wraps and unwraps database key with unique salts and rejects wrong PIN or tampering', () {
      final crypto = PinCrypto();
      const dbKey =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

      final env1 = crypto.wrapDatabaseKey(pin: '482910', databaseKey: dbKey);
      final env2 = crypto.wrapDatabaseKey(pin: '482910', databaseKey: dbKey);

      expect(env1.saltBase64, isNot(equals(env2.saltBase64)));
      expect(env1.wrappedDekBase64, isNot(equals(env2.wrappedDekBase64)));
      expect(
        crypto.unwrapDatabaseKey(pin: '482910', envelope: env1),
        equals(dbKey),
      );
      expect(crypto.unwrapDatabaseKey(pin: '000000', envelope: env1), isNull);

      final tamperedWrapped = base64Decode(env1.wrappedDekBase64);
      tamperedWrapped[0] ^= 0xff;
      final tamperedEnv = PinEnvelope(
        saltBase64: env1.saltBase64,
        wrappedDekBase64: base64Encode(tamperedWrapped),
        macBase64: env1.macBase64,
        iterations: env1.iterations,
      );
      expect(
        crypto.unwrapDatabaseKey(pin: '482910', envelope: tamperedEnv),
        isNull,
      );

      final tamperedMac = base64Decode(env1.macBase64);
      tamperedMac[0] ^= 0xff;
      final badMacEnv = PinEnvelope(
        saltBase64: env1.saltBase64,
        wrappedDekBase64: env1.wrappedDekBase64,
        macBase64: base64Encode(tamperedMac),
        iterations: env1.iterations,
      );
      expect(
        crypto.unwrapDatabaseKey(pin: '482910', envelope: badMacEnv),
        isNull,
      );
    });
  });

  group('MethodChannelBiometricAuthClient', () {
    const channel = MethodChannel(
      'tech.softwareologists.vitarca/biometric_auth_test',
    );
    late MethodChannelBiometricAuthClient client;

    setUp(() {
      client = MethodChannelBiometricAuthClient(channel: channel);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('maps availability and all authentication outcomes', () async {
      var nextOutcome = 'authenticated';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isAvailable') return true;
            if (call.method == 'authenticate') return nextOutcome;
            throw MissingPluginException('Unknown');
          });

      expect((await client.isAvailable() as Success<bool>).value, isTrue);

      for (final entry in <String, BiometricAuthOutcome>{
        'authenticated': BiometricAuthOutcome.authenticated,
        'cancelled': BiometricAuthOutcome.cancelled,
        'failed': BiometricAuthOutcome.failed,
        'notAvailable': BiometricAuthOutcome.notAvailable,
        'lockedOut': BiometricAuthOutcome.lockedOut,
        'unexpected': BiometricAuthOutcome.failed,
      }.entries) {
        nextOutcome = entry.key;
        final result = await client.authenticate(reason: 'Unlock');
        expect(
          (result as Success<BiometricAuthOutcome>).value,
          equals(entry.value),
        );
      }
    });

    test(
      'maps MissingPluginException and PlatformException to PlatformFailure',
      () async {
        const missingChannel = MethodChannel(
          'tech.softwareologists.vitarca/biometric_auth_missing',
        );
        final missingClient = MethodChannelBiometricAuthClient(
          channel: missingChannel,
        );
        final missingAvail = await missingClient.isAvailable();
        expect((missingAvail as Failure<bool>).error, isA<PlatformFailure>());

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'BIO_ERROR',
                message: 'sensor busy',
              );
            });

        final bioFailure = await client.authenticate(reason: 'Unlock');
        expect(
          (bioFailure as Failure<BiometricAuthOutcome>).error,
          isA<PlatformFailure>(),
        );
      },
    );
  });
}

class _InMemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(_values.containsKey(key));

  @override
  Future<Result<void>> delete(String key) async {
    _values.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<String?>> read(String key) async => Success(_values[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    _values[key] = value;
    return const Success(null);
  }
}

class _FailingSecureKeyStore implements SecureKeyStore {
  @override
  Future<Result<bool>> containsKey(String key) async =>
      const Failure(PlatformFailure('Keystore unavailable'));

  @override
  Future<Result<void>> delete(String key) async =>
      const Failure(PlatformFailure('Keystore unavailable'));

  @override
  Future<Result<String?>> read(String key) async =>
      const Failure(PlatformFailure('Keystore unavailable'));

  @override
  Future<Result<void>> write(String key, String value) async =>
      const Failure(PlatformFailure('Keystore unavailable'));
}
