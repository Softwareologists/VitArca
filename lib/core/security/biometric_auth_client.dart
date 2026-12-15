import 'package:open_health/core/utils/result.dart';

enum BiometricAuthOutcome {
  authenticated,
  cancelled,
  failed,
  notAvailable,
  lockedOut,
}

abstract class BiometricAuthClient {
  Future<Result<bool>> isAvailable();

  Future<Result<BiometricAuthOutcome>> authenticate({required String reason});
}
