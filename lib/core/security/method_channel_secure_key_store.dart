import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/utils/result.dart';

class MethodChannelSecureKeyStore implements SecureKeyStore {
  MethodChannelSecureKeyStore({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/secure_storage');

  final MethodChannel _channel;

  @override
  Future<Result<String?>> read(String key) async {
    try {
      final value = await _channel.invokeMethod<String>('read', {'key': key});
      return Success(value);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Secure storage channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to read from secure storage: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> write(String key, String value) async {
    try {
      await _channel.invokeMethod<void>('write', {'key': key, 'value': value});
      return const Success(null);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Secure storage channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to write to secure storage: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> delete(String key) async {
    try {
      await _channel.invokeMethod<void>('delete', {'key': key});
      return const Success(null);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Secure storage channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to delete from secure storage: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<bool>> containsKey(String key) async {
    try {
      final exists = await _channel.invokeMethod<bool>('containsKey', {
        'key': key,
      });
      return Success(exists ?? false);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Secure storage channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to query secure storage: ${error.message}',
          cause: error,
        ),
      );
    }
  }
}
