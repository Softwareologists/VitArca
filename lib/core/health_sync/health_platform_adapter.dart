import 'package:equatable/equatable.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/utils/result.dart';

enum HealthPlatformAvailability {
  available,
  notInstalled,
  updateRequired,
  unsupported;

  bool get isAvailable => this == HealthPlatformAvailability.available;
}

class HealthPermissionSet extends Equatable {
  const HealthPermissionSet({this.read = const {}, this.write = const {}});

  final Set<String> read;
  final Set<String> write;

  static const HealthPermissionSet none = HealthPermissionSet();

  @override
  List<Object?> get props => [read, write];
}

/// Extension point for clinical data (medications, conditions, clinical labs)
/// that the platform exposes as FHIR-like records rather than quantity samples.
abstract class HealthClinicalHook {
  String get id;

  Future<Result<HealthClinicalBatch>> fetch({
    required String profileId,
    String? checkpoint,
  });
}

abstract class HealthPlatformAdapter {
  HealthPlatform get platform;

  List<HealthClinicalHook> get clinicalHooks => const [];

  Future<Result<HealthPlatformAvailability>> checkAvailability();

  Future<Result<HealthPermissionSet>> grantedPermissions(
    HealthPermissionSet requested,
  );

  Future<Result<HealthPermissionSet>> requestPermissions(
    HealthPermissionSet requested,
  );

  Future<Result<HealthReadBatch>> read(HealthReadRequest request);

  Future<Result<HealthWriteResult>> write(HealthWriteRequest request);

  /// Deletes records VitArca wrote earlier, matched by client record id.
  Future<Result<HealthDeleteResult>> delete(HealthDeleteRequest request);
}
