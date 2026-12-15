import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';

class MethodChannelNetworkStatusPort implements NetworkStatusPort {
  MethodChannelNetworkStatusPort({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/cloud_backup');

  final MethodChannel _channel;

  @override
  Future<Result<NetworkTransport>> currentTransport() async {
    try {
      final raw = await _channel.invokeMethod<String>(
        'currentNetworkTransport',
      );
      return switch (raw) {
        'wifi' => const Success(NetworkTransport.wifi),
        'cellular' => const Success(NetworkTransport.cellular),
        'ethernet' => const Success(NetworkTransport.ethernet),
        'offline' => const Success(NetworkTransport.offline),
        _ => const Success(NetworkTransport.unknown),
      };
    } on MissingPluginException {
      return const Success(NetworkTransport.unknown);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to inspect network connection.',
          cause: error,
        ),
      );
    }
  }
}
