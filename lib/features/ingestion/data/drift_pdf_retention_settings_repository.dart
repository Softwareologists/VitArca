import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_retention_policy.dart';

class DriftPdfRetentionSettingsRepository
    implements PdfRetentionSettingsRepository {
  const DriftPdfRetentionSettingsRepository(this._db);

  static const String _settingsKey = 'pdf_retention_mode';

  final AppDatabase _db;

  @override
  Future<Result<PdfRetentionMode>> getGlobalMode() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_settingsKey))).getSingleOrNull();
      if (row == null) {
        return const Success(PdfRetentionMode.keepCompressed);
      }
      return Success(PdfRetentionMode.fromWire(row.value));
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read PDF retention policy: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> setGlobalMode(PdfRetentionMode mode) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _settingsKey,
              value: mode.wireValue,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save PDF retention policy: $error',
          cause: error,
        ),
      );
    }
  }
}
