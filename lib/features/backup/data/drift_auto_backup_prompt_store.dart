import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/features/backup/domain/auto_backup_prompt_store.dart';

/// Keeps the prompt flag in the `syncState` row `auto_backup_prompt_shown_v1`.
class DriftAutoBackupPromptStore implements AutoBackupPromptStore {
  DriftAutoBackupPromptStore(this._db);

  static const String _key = 'auto_backup_prompt_shown_v1';

  final AppDatabase _db;

  @override
  Future<bool> wasShown() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(_key))).getSingleOrNull();
    return row != null;
  }

  @override
  Future<void> markShown() => _db
      .into(_db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(
          key: _key,
          value: 'true',
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
}
