import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/security/domain/app_lock_models.dart';
import 'package:open_health/features/security/domain/app_lock_service.dart';

final appLockServicePortProvider = Provider<AppLockService?>((ref) => null);

final appLockClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class AppLockController extends AsyncNotifier<AppLockState> {
  DateTime? _backgroundedAt;

  @override
  Future<AppLockState> build() async {
    final service = ref.watch(appLockServicePortProvider);
    if (service == null) {
      return AppLockState.unlockedDisabled();
    }
    final result = await service.loadInitialState();
    return result.when(
      success: (loaded) => loaded,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> submitPin(String pin) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.verifyPinAndUnlock(pin);
    switch (result) {
      case Success<String>():
        _backgroundedAt = null;
        state = AsyncData(
          current.copyWith(
            isLocked: false,
            failedAttempts: 0,
            clearLockout: true,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<String>(error: final error):
        await _syncFailureState(service, current, error.message);
        return Failure(error);
    }
  }

  Future<Result<void>> authenticateWithBiometrics() async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.unlockWithBiometrics();
    switch (result) {
      case Success<void>():
        _backgroundedAt = null;
        state = AsyncData(
          current.copyWith(
            isLocked: false,
            failedAttempts: 0,
            clearLockout: true,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<void>(error: final error):
        state = AsyncData(current.copyWith(errorMessage: error.message));
        return Failure(error);
    }
  }

  void lockNow() {
    final current = state.valueOrNull;
    if (current == null || !current.isLockEnabled) return;
    _backgroundedAt = null;
    state = AsyncData(current.copyWith(isLocked: true, clearError: true));
  }

  void onAppBackgrounded() {
    final current = state.valueOrNull;
    if (current == null || !current.isLockEnabled || current.isLocked) {
      return;
    }
    _backgroundedAt ??= ref.read(appLockClockProvider)();
  }

  void onAppResumed() {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    final current = state.valueOrNull;
    final service = ref.read(appLockServicePortProvider);
    if (backgroundedAt == null ||
        current == null ||
        service == null ||
        !current.isLockEnabled ||
        current.isLocked) {
      return;
    }

    final config = AppLockConfig(
      isEnabled: current.isLockEnabled,
      biometricsEnabled: current.biometricsEnabled,
      autoLockTimeout: current.autoLockTimeout,
      failedAttempts: current.failedAttempts,
      lockoutUntilEpochMs: current.lockoutUntil?.millisecondsSinceEpoch,
    );
    final now = ref.read(appLockClockProvider)();
    if (service.shouldLockAfterBackground(
      config: config,
      backgroundedAt: backgroundedAt,
      now: now,
    )) {
      state = AsyncData(current.copyWith(isLocked: true, clearError: true));
    }
  }

  Future<Result<void>> enablePinLock({
    required String pin,
    bool enableBiometrics = false,
    AutoLockTimeout autoLockTimeout = AutoLockTimeout.oneMinute,
  }) async {
    final service = ref.read(appLockServicePortProvider);
    if (service == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.enablePinLock(
      pin: pin,
      enableBiometrics: enableBiometrics,
      autoLockTimeout: autoLockTimeout,
    );
    return switch (result) {
      Success<AppLockState>(value: final next) => () {
        _backgroundedAt = null;
        state = AsyncData(next);
        return const Success(null);
      }(),
      Failure<AppLockState>(error: final error) => Failure(error),
    };
  }

  Future<Result<void>> disablePinLock({required String currentPin}) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.disablePinLock(currentPin: currentPin);
    switch (result) {
      case Success<AppLockState>(value: final next):
        _backgroundedAt = null;
        state = AsyncData(next);
        return const Success(null);
      case Failure<AppLockState>(error: final error):
        await _syncFailureState(service, current, error.message);
        return Failure(error);
    }
  }

  Future<Result<void>> rotatePin({
    required String currentPin,
    required String newPin,
  }) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.rotatePin(
      currentPin: currentPin,
      newPin: newPin,
    );
    switch (result) {
      case Success<AppLockState>(value: final next):
        state = AsyncData(next);
        return const Success(null);
      case Failure<AppLockState>(error: final error):
        await _syncFailureState(service, current, error.message);
        return Failure(error);
    }
  }

  Future<Result<void>> setBiometricsEnabled(bool enabled) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.setBiometricsEnabled(enabled);
    return switch (result) {
      Success<AppLockConfig>(value: final config) => () {
        state = AsyncData(
          current.copyWith(
            biometricsEnabled: config.biometricsEnabled,
            clearError: true,
          ),
        );
        return const Success(null);
      }(),
      Failure<AppLockConfig>(error: final error) => Failure(error),
    };
  }

  Future<Result<void>> setAutoLockTimeout(AutoLockTimeout timeout) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.valueOrNull;
    if (service == null || current == null) {
      return const Failure(ValidationFailure('App lock is unavailable.'));
    }

    final result = await service.setAutoLockTimeout(timeout);
    return switch (result) {
      Success<AppLockConfig>(value: final config) => () {
        state = AsyncData(
          current.copyWith(
            autoLockTimeout: config.autoLockTimeout,
            clearError: true,
          ),
        );
        return const Success(null);
      }(),
      Failure<AppLockConfig>(error: final error) => Failure(error),
    };
  }

  void clearError() {
    final current = state.valueOrNull;
    if (current == null || current.errorMessage == null) return;
    state = AsyncData(current.copyWith(clearError: true));
  }

  Future<void> _syncFailureState(
    AppLockService service,
    AppLockState current,
    String errorMessage,
  ) async {
    final configResult = await service.loadConfig();
    if (configResult is Success<AppLockConfig>) {
      final config = configResult.value;
      state = AsyncData(
        current.copyWith(
          failedAttempts: config.failedAttempts,
          lockoutUntil: config.lockoutUntil,
          clearLockout: config.lockoutUntil == null,
          errorMessage: errorMessage,
        ),
      );
      return;
    }
    state = AsyncData(current.copyWith(errorMessage: errorMessage));
  }
}

final appLockControllerProvider =
    AsyncNotifierProvider<AppLockController, AppLockState>(
      AppLockController.new,
    );
