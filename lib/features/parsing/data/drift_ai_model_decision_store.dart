import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/ai_model_prompt_policy.dart';

class DriftAiModelDecisionStore implements AiModelDecisionStore {
  const DriftAiModelDecisionStore(this._db);

  final AppDatabase _db;

  @override
  Future<Result<AiModelOnboardingDecision?>> load() async {
    try {
      final row =
          await (_db.select(_db.syncState)
                ..where((s) => s.key.equals(aiModelOnboardingDecisionKey)))
              .getSingleOrNull();
      if (row == null) return const Success(null);
      final decision = AiModelOnboardingDecision.values
          .where((d) => d.name == row.value)
          .firstOrNull;
      return Success(decision);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read the AI model choice: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> save(AiModelOnboardingDecision decision) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: aiModelOnboardingDecisionKey,
              value: decision.name,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save the AI model choice: $error',
          cause: error,
        ),
      );
    }
  }
}
