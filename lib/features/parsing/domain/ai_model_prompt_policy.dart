import 'package:vitarca/core/utils/result.dart';

/// The `SyncState` key holding the stored [AiModelOnboardingDecision].
const String aiModelOnboardingDecisionKey = 'ai_model_onboarding_decision';

enum AiModelOnboardingDecision { downloadNow, waitForWifi, continueWithoutAi }

abstract class AiModelDecisionStore {
  Future<Result<AiModelOnboardingDecision?>> load();

  Future<Result<void>> save(AiModelOnboardingDecision decision);
}
