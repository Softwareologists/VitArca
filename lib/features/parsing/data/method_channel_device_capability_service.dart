import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/device_capability.dart';

class MethodChannelDeviceCapabilityService implements DeviceCapabilityService {
  MethodChannelDeviceCapabilityService({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(
            'tech.softwareologists.vitarca/device_capability',
          );

  final MethodChannel _channel;

  @override
  Future<Result<DeviceCapability>> getCapabilities() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getDeviceCapabilities',
      );
      if (raw == null) {
        return const Failure(
          PlatformFailure('Device capability channel returned null.'),
        );
      }

      final totalRamMb = _asInt(raw['totalRamMb']);
      final availableRamMb = _asInt(raw['availableRamMb']);
      final freeStorageMb = _asInt(raw['freeStorageMb']);
      final isLowRamDevice = _asBool(raw['isLowRamDevice']) ?? false;
      final socModel = _asNonEmptyString(raw['socModel']);
      final cpuCores = _asInt(raw['cpuCores']) ?? 1;
      final platform = _asNonEmptyString(raw['platform']) ?? 'unknown';

      if (totalRamMb == null ||
          totalRamMb <= 0 ||
          availableRamMb == null ||
          availableRamMb < 0 ||
          freeStorageMb == null ||
          freeStorageMb < 0 ||
          cpuCores <= 0) {
        return const Failure(
          PlatformFailure('Device capability payload had invalid metrics.'),
        );
      }

      return Success(
        DeviceCapability(
          totalRamMb: totalRamMb,
          availableRamMb: availableRamMb,
          freeStorageMb: freeStorageMb,
          isLowRamDevice: isLowRamDevice,
          socModel: socModel,
          cpuCores: cpuCores,
          platform: platform,
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Device capability channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to query device capabilities: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  static bool? _asBool(Object? value) {
    if (value is bool) return value;
    return null;
  }

  static String? _asNonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
