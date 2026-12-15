import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/biometric_auth_client.dart';
import 'package:vitarca/core/utils/result.dart';

class MethodChannelBiometricAuthClient implements BiometricAuthClient {
  MethodChannelBiometricAuthClient({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/biometric_auth');

  final MethodChannel _channel;

  @override
  Future<Result<bool>> isAvailable() async {
    try {
      final available = await _channel.invokeMethod<bool>('isAvailable');
      return Success(available ?? false);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Biometric auth channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to check biometric availability: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<BiometricAuthOutcome>> authenticate({
    required String reason,
  }) async {
    try {
      final rawOutcome = await _channel.invokeMethod<String>('authenticate', {
        'reason': reason,
      });
      return Success(_mapOutcome(rawOutcome));
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Biometric auth channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Biometric authentication failed: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  static BiometricAuthOutcome _mapOutcome(String? raw) {
    return switch (raw) {
      'authenticated' => BiometricAuthOutcome.authenticated,
      'cancelled' => BiometricAuthOutcome.cancelled,
      'notAvailable' => BiometricAuthOutcome.notAvailable,
      'lockedOut' => BiometricAuthOutcome.lockedOut,
      'failed' || _ => BiometricAuthOutcome.failed,
    };
  }
}
