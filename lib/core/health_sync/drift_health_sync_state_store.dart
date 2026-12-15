import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/health_sync/health_sync_state_store.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';

class DriftHealthSyncStateStore implements HealthSyncStateStore {
  DriftHealthSyncStateStore(this._db);

  final AppDatabase _db;

  @override
  Future<Result<String?>> read(String key) async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(key))).getSingleOrNull();
      return Success(row?.value);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to read sync state: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> write(String key, String value) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: key,
              value: value,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to write sync state: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> delete(String key) async {
    try {
      await (_db.delete(_db.syncState)..where((s) => s.key.equals(key))).go();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete sync state: $error', cause: error),
      );
    }
  }
}
