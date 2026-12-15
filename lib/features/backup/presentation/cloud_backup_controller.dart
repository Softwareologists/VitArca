import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_service.dart';

final cloudBackupServicePortProvider = Provider<CloudBackupService?>(
  (ref) => null,
);

class CloudBackupUiState extends Equatable {
  const CloudBackupUiState({
    required this.settings,
    required this.availableBackends,
    required this.hasPassphrase,
    required this.snapshots,
    this.isBusy = false,
    this.statusMessage,
    this.statusIsError = false,
  });

  const CloudBackupUiState.unconfigured()
    : settings = const CloudBackupSettings(),
      availableBackends = const {},
      hasPassphrase = false,
      snapshots = const [],
      isBusy = false,
      statusMessage = null,
      statusIsError = false;

  final CloudBackupSettings settings;
  final Map<CloudBackupBackend, bool> availableBackends;
  final bool hasPassphrase;
  final List<CloudBackupSnapshot> snapshots;
  final bool isBusy;
  final String? statusMessage;
  final bool statusIsError;

  CloudBackupUiState copyWith({
    CloudBackupSettings? settings,
    Map<CloudBackupBackend, bool>? availableBackends,
    bool? hasPassphrase,
    List<CloudBackupSnapshot>? snapshots,
    bool? isBusy,
    String? statusMessage,
    bool clearStatusMessage = false,
    bool? statusIsError,
  }) {
    return CloudBackupUiState(
      settings: settings ?? this.settings,
      availableBackends: availableBackends ?? this.availableBackends,
      hasPassphrase: hasPassphrase ?? this.hasPassphrase,
      snapshots: snapshots ?? this.snapshots,
      isBusy: isBusy ?? this.isBusy,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      statusIsError: statusIsError ?? this.statusIsError,
    );
  }

  @override
  List<Object?> get props => [
    settings,
    availableBackends,
    hasPassphrase,
    snapshots,
    isBusy,
    statusMessage,
    statusIsError,
  ];
}

class CloudBackupController extends AsyncNotifier<CloudBackupUiState> {
  @override
  Future<CloudBackupUiState> build() async {
    final service = ref.watch(cloudBackupServicePortProvider);
    if (service == null) {
      return const CloudBackupUiState.unconfigured();
    }
    return _loadSnapshotState(service);
  }

  Future<CloudBackupUiState> _loadSnapshotState(
    CloudBackupService service, {
    String? statusMessage,
    bool statusIsError = false,
  }) async {
    final settingsResult = await service.loadSettings();
    final settings = switch (settingsResult) {
      Success<CloudBackupSettings>(value: final value) => value,
      Failure<CloudBackupSettings>(error: final error) => throw error,
    };
    final availability = await service.availableBackends();
    final passphraseResult = await service.hasStoredPassphrase();
    final hasPassphrase =
        passphraseResult is Success<bool> && passphraseResult.value;

    var snapshots = const <CloudBackupSnapshot>[];
    String? nextMessage = statusMessage;
    var nextIsError = statusIsError;

    if (settings.isConnected) {
      final listResult = await service.listSnapshots(backend: settings.backend);
      switch (listResult) {
        case Success<List<CloudBackupSnapshot>>(value: final items):
          snapshots = items;
        case Failure<List<CloudBackupSnapshot>>(error: final error):
          nextMessage ??= error.message;
          nextIsError = true;
      }
    }

    return CloudBackupUiState(
      settings: settings,
      availableBackends: availability,
      hasPassphrase: hasPassphrase,
      snapshots: snapshots,
      isBusy: false,
      statusMessage: nextMessage,
      statusIsError: nextIsError,
    );
  }

  Future<void> refresh() async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(current.copyWith(isBusy: true));
    }
    state = await AsyncValue.guard(() => _loadSnapshotState(service));
  }

  Future<void> connectBackend(CloudBackupBackend backend) async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.connectBackend(backend);
    switch (result) {
      case Success<CloudAccountInfo>(value: final account):
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage:
                'Connected ${backend.label} (${account.accountLabel}).',
          ),
        );
      case Failure<CloudAccountInfo>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  Future<void> disconnectBackend() async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.disconnectBackend();
    switch (result) {
      case Success<void>():
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage: 'Disconnected cloud backup account.',
          ),
        );
      case Failure<void>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  Future<void> savePassphrase(String passphrase) async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.setPassphrase(passphrase);
    switch (result) {
      case Success<void>():
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage:
                'Encryption passphrase saved securely to device keystore.',
          ),
        );
      case Failure<void>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  Future<void> updateSettings(CloudBackupSettings updated) async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.updateSettings(updated);
    switch (result) {
      case Success<void>():
        state = await AsyncValue.guard(() => _loadSnapshotState(service));
      case Failure<void>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  Future<void> backupNow() async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.backupNow(enforceWifiPolicy: false);
    switch (result) {
      case Success<CloudBackupRunSummary>(value: final summary):
        final pruned = summary.prunedSnapshotIds.isEmpty
            ? ''
            : ' · Pruned ${summary.prunedSnapshotIds.length} old snapshot(s).';
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage:
                'Uploaded encrypted backup (${summary.creationResult.profileCount} profiles, '
                '${summary.creationResult.reportCount} reports)$pruned',
          ),
        );
      case Failure<CloudBackupRunSummary>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  Future<Result<BackupRestoreSummary>> restoreSnapshot({
    required CloudBackupSnapshot snapshot,
    required String passphrase,
    BackupRestoreMode mode = BackupRestoreMode.mergeOverwrite,
  }) async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) {
      return const Failure(
        PlatformFailure('Cloud backup service is unavailable.'),
      );
    }
    _setBusy();
    final result = await service.restoreSnapshot(
      snapshot: snapshot,
      passphrase: passphrase,
      mode: mode,
    );
    switch (result) {
      case Success<BackupRestoreSummary>(value: final summary):
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage:
                'Restored ${summary.profilesImported} profiles, '
                '${summary.reportsImported} reports, '
                '${summary.observationsImported} metrics.',
          ),
        );
      case Failure<BackupRestoreSummary>(error: final error):
        await _reloadWithError(service, error);
    }
    return result;
  }

  Future<void> deleteSnapshot(CloudBackupSnapshot snapshot) async {
    final service = ref.read(cloudBackupServicePortProvider);
    if (service == null) return;
    _setBusy();
    final result = await service.deleteSnapshot(snapshot);
    switch (result) {
      case Success<void>():
        state = await AsyncValue.guard(
          () => _loadSnapshotState(
            service,
            statusMessage: 'Deleted ${snapshot.fileName} from cloud.',
          ),
        );
      case Failure<void>(error: final error):
        await _reloadWithError(service, error);
    }
  }

  void _setBusy() {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(
        current.copyWith(isBusy: true, clearStatusMessage: true),
      );
    }
  }

  Future<void> _reloadWithError(
    CloudBackupService service,
    AppFailure error,
  ) async {
    state = await AsyncValue.guard(
      () => _loadSnapshotState(
        service,
        statusMessage: error.message,
        statusIsError: true,
      ),
    );
  }
}

final cloudBackupControllerProvider =
    AsyncNotifierProvider<CloudBackupController, CloudBackupUiState>(
      CloudBackupController.new,
    );
