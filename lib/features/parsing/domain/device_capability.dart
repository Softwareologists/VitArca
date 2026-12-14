import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

class DeviceCapability extends Equatable {
  const DeviceCapability({
    required this.totalRamMb,
    required this.availableRamMb,
    required this.freeStorageMb,
    this.isLowRamDevice = false,
    this.socModel,
    this.cpuCores = 1,
    this.platform = 'unknown',
  });

  final int totalRamMb;
  final int availableRamMb;
  final int freeStorageMb;
  final bool isLowRamDevice;
  final String? socModel;
  final int cpuCores;
  final String platform;

  @override
  List<Object?> get props => [
    totalRamMb,
    availableRamMb,
    freeStorageMb,
    isLowRamDevice,
    socModel,
    cpuCores,
    platform,
  ];
}

abstract class DeviceCapabilityService {
  Future<Result<DeviceCapability>> getCapabilities();
}
