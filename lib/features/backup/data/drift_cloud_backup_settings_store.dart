import 'dart:convert';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';

class DriftCloudBackupSettingsStore implements CloudBackupSettingsStore {
  DriftCloudBackupSettingsStore(this._db, {DateTime Function()? nowProvider})
    : _nowProvider = nowProvider ?? DateTime.now;

  static const String _settingsKey = 'cloud_backup_settings_v1';

  final AppDatabase _db;
  final DateTime Function() _nowProvider;

  @override
  Future<Result<CloudBackupSettings>> load() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_settingsKey))).getSingleOrNull();
      if (row == null || row.value.trim().isEmpty) {
        return const Success(CloudBackupSettings());
      }
      final decoded = jsonDecode(row.value);
      if (decoded is! Map<String, Object?>) {
        return const Success(CloudBackupSettings());
      }
      return Success(CloudBackupSettings.fromJson(decoded));
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to load cloud backup settings: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> save(CloudBackupSettings settings) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _settingsKey,
              value: jsonEncode(settings.toJson()),
              updatedAt: _nowProvider().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save cloud backup settings: $error',
          cause: error,
        ),
      );
    }
  }
}
