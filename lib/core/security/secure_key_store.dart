import 'package:open_health/core/utils/result.dart';

abstract class SecureKeyStore {
  Future<Result<String?>> read(String key);

  Future<Result<void>> write(String key, String value);

  Future<Result<void>> delete(String key);

  Future<Result<bool>> containsKey(String key);
}
