import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_platform_adapter.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/utils/result.dart';

class UnsupportedHealthPlatformAdapter implements HealthPlatformAdapter {
  const UnsupportedHealthPlatformAdapter({
    this.platform = HealthPlatform.healthConnect,
  });

  @override
  final HealthPlatform platform;

  @override
  List<HealthClinicalHook> get clinicalHooks => const [];

  @override
  Future<Result<HealthPlatformAvailability>> checkAvailability() async =>
      const Success(HealthPlatformAvailability.unsupported);

  @override
  Future<Result<HealthPermissionSet>> grantedPermissions(
    HealthPermissionSet requested,
  ) async => const Success(HealthPermissionSet.none);

  @override
  Future<Result<HealthPermissionSet>> requestPermissions(
    HealthPermissionSet requested,
  ) async => const Success(HealthPermissionSet.none);

  @override
  Future<Result<HealthReadBatch>> read(HealthReadRequest request) async =>
      const Success(HealthReadBatch());

  @override
  Future<Result<HealthWriteResult>> write(HealthWriteRequest request) async =>
      const Success(HealthWriteResult());

  @override
  Future<Result<HealthDeleteResult>> delete(
    HealthDeleteRequest request,
  ) async => const Success(HealthDeleteResult());
}
