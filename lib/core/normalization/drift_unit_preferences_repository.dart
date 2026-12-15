import 'dart:convert';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/unit_preferences.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/utils/result.dart';

class DriftUnitPreferencesRepository implements UnitPreferencesRepository {
  const DriftUnitPreferencesRepository(
    this._db, {
    required this.fallbackSystem,
  });

  static const String _settingsKey = 'unit_preferences_v1';

  final AppDatabase _db;
  final UnitSystem fallbackSystem;

  @override
  Future<Result<UnitPreferences?>> load() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_settingsKey))).getSingleOrNull();
      if (row == null) return const Success(null);

      final decoded = jsonDecode(row.value);
      if (decoded is! Map<String, Object?>) {
        return const Success(null);
      }
      return Success(
        UnitPreferences.fromJson(decoded, fallbackSystem: fallbackSystem),
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to read unit preferences: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> save(UnitPreferences preferences) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _settingsKey,
              value: jsonEncode(preferences.toJson()),
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save unit preferences: $error', cause: error),
      );
    }
  }
}
