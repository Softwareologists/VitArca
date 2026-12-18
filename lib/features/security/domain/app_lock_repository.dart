import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';

abstract class AppLockRepository {
  Future<Result<AppLockConfig>> loadConfig();

  Future<Result<void>> saveConfig(AppLockConfig config);

  Future<Result<PinEnvelope?>> loadPinEnvelope();

  Future<Result<void>> savePinEnvelope(PinEnvelope envelope);

  Future<Result<void>> deletePinEnvelope();
}
