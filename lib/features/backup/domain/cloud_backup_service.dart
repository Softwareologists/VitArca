import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/security/secure_key_store.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';
import 'package:vitarca/features/backup/domain/encrypted_backup_service.dart';

class CloudBackupService {
  CloudBackupService({
    required this._encryptedBackupService,
    required Map<CloudBackupBackend, CloudBackupProvider> providers,
    required this._settingsStore,
    required this._secureKeyStore,
    required this._networkStatusPort,
    this.debounceDuration = const Duration(seconds: 15),
    DateTime Function()? nowProvider,
  }) : _providers = Map.unmodifiable(providers),
       _nowProvider = nowProvider ?? DateTime.now;

  static const String cloudPassphraseKey = 'vitarca_cloud_backup_passphrase';
  static const int minPassphraseLength = 8;

  final EncryptedBackupService _encryptedBackupService;
  final Map<CloudBackupBackend, CloudBackupProvider> _providers;
  final CloudBackupSettingsStore _settingsStore;
  final SecureKeyStore _secureKeyStore;
  final NetworkStatusPort _networkStatusPort;
  final Duration debounceDuration;
  final DateTime Function() _nowProvider;

  Timer? _debounceTimer;
  Future<Result<CloudBackupRunSummary>>? _inFlightBackup;

  Future<Result<CloudBackupSettings>> loadSettings() => _settingsStore.load();

  Future<Result<void>> updateSettings(CloudBackupSettings settings) {
    final normalized = settings.copyWith(
      retentionCount: settings.retentionCount.clamp(1, 30),
    );
    return _settingsStore.save(normalized);
  }

  Future<Map<CloudBackupBackend, bool>> availableBackends() async {
    final availability = <CloudBackupBackend, bool>{};
    for (final entry in _providers.entries) {
      final result = await entry.value.isAvailable();
      availability[entry.key] = result is Success<bool> && result.value;
    }
    return availability;
  }

  Future<Result<bool>> hasStoredPassphrase() async {
    final readResult = await _secureKeyStore.read(cloudPassphraseKey);
    return switch (readResult) {
      Success<String?>(value: final value) => Success(
        value != null && value.length >= minPassphraseLength,
      ),
      Failure<String?>(error: final error) => Failure(error),
    };
  }

  Future<Result<void>> setPassphrase(String passphrase) async {
    if (passphrase.length < minPassphraseLength) {
      return const Failure(
        ValidationFailure(
          'Cloud backup passphrase must be at least $minPassphraseLength characters.',
        ),
      );
    }
    return _secureKeyStore.write(cloudPassphraseKey, passphrase);
  }

  Future<Result<void>> clearPassphrase() =>
      _secureKeyStore.delete(cloudPassphraseKey);

  Future<Result<CloudAccountInfo>> connectBackend(
    CloudBackupBackend backend,
  ) async {
    if (backend == CloudBackupBackend.none) {
      return const Failure(
        ValidationFailure('Select a cloud backup provider to connect.'),
      );
    }
    final provider = _providers[backend];
    if (provider == null) {
      return Failure(
        PlatformFailure('${backend.label} is not available on this device.'),
      );
    }

    final availableResult = await provider.isAvailable();
    if (availableResult is Failure<bool>) {
      return Failure(availableResult.error);
    }
    if (!(availableResult as Success<bool>).value) {
      return Failure(
        PlatformFailure('${backend.label} is unavailable on this platform.'),
      );
    }

    final signInResult = await provider.signIn();
    if (signInResult is Failure<CloudAccountInfo>) {
      return Failure(signInResult.error);
    }
    final account = (signInResult as Success<CloudAccountInfo>).value;

    final settingsResult = await _settingsStore.load();
    final current = settingsResult is Success<CloudBackupSettings>
        ? settingsResult.value
        : const CloudBackupSettings();
    final saveResult = await _settingsStore.save(
      current.copyWith(
        backend: backend,
        accountLabel: account.accountLabel,
        clearLastError: true,
      ),
    );
    if (saveResult is Failure<void>) {
      return Failure(saveResult.error);
    }
    return Success(account);
  }

  Future<Result<void>> disconnectBackend() async {
    final settingsResult = await _settingsStore.load();
    if (settingsResult is Failure<CloudBackupSettings>) {
      return Failure(settingsResult.error);
    }
    final current = (settingsResult as Success<CloudBackupSettings>).value;
    final provider = _providers[current.backend];
    if (provider != null) {
      final signOutResult = await provider.signOut();
      if (signOutResult is Failure<void>) {
        return Failure(signOutResult.error);
      }
    }

    return _settingsStore.save(
      current.copyWith(
        backend: CloudBackupBackend.none,
        autoBackupEnabled: false,
        clearAccountLabel: true,
        clearLastError: true,
      ),
    );
  }

  Future<Result<List<CloudBackupSnapshot>>> listSnapshots({
    CloudBackupBackend? backend,
  }) async {
    final resolvedBackend = await _resolveTargetBackend(backend);
    if (resolvedBackend is Failure<CloudBackupBackend>) {
      return Failure(resolvedBackend.error);
    }
    final target = (resolvedBackend as Success<CloudBackupBackend>).value;
    final provider = _providers[target];
    if (provider == null) {
      return Failure(
        ValidationFailure('Cloud provider ${target.label} is not connected.'),
      );
    }

    final listResult = await provider.listSnapshots();
    if (listResult is Failure<List<CloudBackupSnapshot>>) {
      return Failure(listResult.error);
    }
    final sorted = List<CloudBackupSnapshot>.from(
      (listResult as Success<List<CloudBackupSnapshot>>).value,
    )..sort(_compareNewestFirst);
    return Success(sorted);
  }

  Future<Result<void>> deleteSnapshot(CloudBackupSnapshot snapshot) async {
    final provider = _providers[snapshot.backend];
    if (provider == null) {
      return Failure(
        ValidationFailure(
          'Cloud provider ${snapshot.backend.label} is not available.',
        ),
      );
    }
    return provider.deleteSnapshot(snapshot.id);
  }

  Future<Result<CloudBackupRunSummary>> backupNow({
    String? passphraseOverride,
    bool enforceWifiPolicy = false,
  }) async {
    final existing = _inFlightBackup;
    if (existing != null) {
      return existing;
    }

    final future = _executeBackupNow(
      passphraseOverride: passphraseOverride,
      enforceWifiPolicy: enforceWifiPolicy,
    );
    _inFlightBackup = future;
    try {
      return await future;
    } finally {
      _inFlightBackup = null;
    }
  }

  Future<Result<CloudAutoBackupResult>> runScheduledBackupIfDue({
    bool force = false,
  }) async {
    final settingsResult = await _settingsStore.load();
    if (settingsResult is Failure<CloudBackupSettings>) {
      return Failure(settingsResult.error);
    }
    final settings = (settingsResult as Success<CloudBackupSettings>).value;

    if (!settings.autoBackupEnabled) {
      return const Success(
        CloudAutoBackupResult(status: CloudAutoBackupStatus.skippedDisabled),
      );
    }
    if (!settings.isConnected || _providers[settings.backend] == null) {
      return const Success(
        CloudAutoBackupResult(
          status: CloudAutoBackupStatus.skippedNotConnected,
        ),
      );
    }

    final passphraseResult = await _secureKeyStore.read(cloudPassphraseKey);
    if (passphraseResult is Failure<String?>) {
      return Failure(passphraseResult.error);
    }
    final passphrase = (passphraseResult as Success<String?>).value;
    if (passphrase == null || passphrase.length < minPassphraseLength) {
      return const Success(
        CloudAutoBackupResult(
          status: CloudAutoBackupStatus.skippedNoPassphrase,
        ),
      );
    }

    if (!force && settings.schedule == CloudBackupSchedule.manualOnly) {
      return const Success(
        CloudAutoBackupResult(status: CloudAutoBackupStatus.skippedNotDue),
      );
    }

    if (!force && settings.lastBackupAt != null) {
      final interval = settings.schedule.interval;
      if (interval != null) {
        final elapsed = _nowProvider().toUtc().difference(
          settings.lastBackupAt!.toUtc(),
        );
        if (elapsed < interval) {
          return const Success(
            CloudAutoBackupResult(status: CloudAutoBackupStatus.skippedNotDue),
          );
        }
      }
    }

    if (settings.wifiOnly) {
      final transportResult = await _networkStatusPort.currentTransport();
      if (transportResult is Failure<NetworkTransport>) {
        return Failure(transportResult.error);
      }
      final transport = (transportResult as Success<NetworkTransport>).value;
      if (!_isUnmeteredTransport(transport)) {
        return const Success(
          CloudAutoBackupResult(
            status: CloudAutoBackupStatus.skippedWifiRequired,
          ),
        );
      }
    }

    final runResult = await backupNow(
      passphraseOverride: passphrase,
      enforceWifiPolicy: true,
    );
    return switch (runResult) {
      Success<CloudBackupRunSummary>(value: final summary) => Success(
        CloudAutoBackupResult(
          status: CloudAutoBackupStatus.uploaded,
          runSummary: summary,
        ),
      ),
      Failure<CloudBackupRunSummary>(error: final error) => Failure(error),
    };
  }

  void scheduleDebouncedBackup({
    void Function(Result<CloudAutoBackupResult> result)? onComplete,
  }) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () async {
      final result = await runScheduledBackupIfDue(force: true);
      onComplete?.call(result);
    });
  }

  void dispose() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  Future<Result<BackupRestoreSummary>> restoreSnapshot({
    required CloudBackupSnapshot snapshot,
    required String passphrase,
    BackupRestoreMode mode = BackupRestoreMode.mergeOverwrite,
  }) async {
    if (passphrase.isEmpty) {
      return const Failure(
        ValidationFailure('Enter the backup passphrase to restore.'),
      );
    }
    final provider = _providers[snapshot.backend];
    if (provider == null) {
      return Failure(
        ValidationFailure(
          'Cloud provider ${snapshot.backend.label} is not available.',
        ),
      );
    }

    final downloadResult = await provider.downloadSnapshot(snapshot.id);
    if (downloadResult is Failure<Uint8List>) {
      return Failure(downloadResult.error);
    }
    final encryptedBytes = (downloadResult as Success<Uint8List>).value;

    final expectedSha = snapshot.sha256;
    if (expectedSha != null && expectedSha.isNotEmpty) {
      final actualSha = sha256.convert(encryptedBytes).toString();
      if (actualSha != expectedSha) {
        return const Failure(
          ValidationFailure('Cloud backup file failed integrity verification.'),
        );
      }
    }

    return _encryptedBackupService.restoreEncryptedBackup(
      archiveBytes: encryptedBytes,
      passphrase: passphrase,
      mode: mode,
    );
  }

  Future<Result<CloudBackupRunSummary>> _executeBackupNow({
    String? passphraseOverride,
    required bool enforceWifiPolicy,
  }) async {
    final settingsResult = await _settingsStore.load();
    if (settingsResult is Failure<CloudBackupSettings>) {
      return Failure(settingsResult.error);
    }
    final settings = (settingsResult as Success<CloudBackupSettings>).value;

    if (!settings.isConnected) {
      return Failure(
        ValidationFailure(
          'Connect ${cloudBackendNames(_providers.keys)} before backing up.',
        ),
      );
    }
    final provider = _providers[settings.backend];
    if (provider == null) {
      return Failure(
        PlatformFailure('${settings.backend.label} provider is not available.'),
      );
    }

    if (enforceWifiPolicy && settings.wifiOnly) {
      final transportResult = await _networkStatusPort.currentTransport();
      if (transportResult is Failure<NetworkTransport>) {
        return Failure(transportResult.error);
      }
      final transport = (transportResult as Success<NetworkTransport>).value;
      if (!_isUnmeteredTransport(transport)) {
        return const Failure(
          NetworkFailure('Cloud backup paused: waiting for Wi-Fi connection.'),
        );
      }
    }

    final passphrase = await _resolvePassphrase(passphraseOverride);
    if (passphrase is Failure<String>) {
      await _recordError(settings, passphrase.error.message);
      return Failure(passphrase.error);
    }
    final resolvedPassphrase = (passphrase as Success<String>).value;

    final backupResult = await _encryptedBackupService.createEncryptedBackup(
      passphrase: resolvedPassphrase,
      includeAttachments: settings.includeAttachments,
    );
    if (backupResult is Failure<BackupCreationResult>) {
      await _recordError(settings, backupResult.error.message);
      return Failure(backupResult.error);
    }
    final created = (backupResult as Success<BackupCreationResult>).value;

    // Verify encrypted VABK framing before any network call leaves the device.
    final headerCheck = _encryptedBackupService.inspectHeader(created.bytes);
    if (headerCheck is Failure<BackupArchiveHeader>) {
      await _recordError(settings, headerCheck.error.message);
      return Failure(headerCheck.error);
    }

    final digest = sha256.convert(created.bytes).toString();
    final nowUtc = _nowProvider().toUtc();
    final fileName = _formatBackupFileName(nowUtc);

    final uploadResult = await provider.uploadSnapshot(
      fileName: fileName,
      encryptedBytes: created.bytes,
      sha256: digest,
    );
    if (uploadResult is Failure<CloudBackupSnapshot>) {
      await _recordError(settings, uploadResult.error.message);
      return Failure(uploadResult.error);
    }
    final uploaded = (uploadResult as Success<CloudBackupSnapshot>).value;

    final prunedIds = await _pruneStaleSnapshots(
      provider: provider,
      retentionCount: settings.retentionCount.clamp(1, 30),
      keepSnapshotId: uploaded.id,
    );

    await _settingsStore.save(
      settings.copyWith(
        lastBackupAt: nowUtc,
        lastBackupSnapshotId: uploaded.id,
        clearLastError: true,
      ),
    );

    return Success(
      CloudBackupRunSummary(
        snapshot: uploaded,
        creationResult: created,
        prunedSnapshotIds: prunedIds,
      ),
    );
  }

  Future<Result<String>> _resolvePassphrase(String? override) async {
    if (override != null) {
      if (override.length < minPassphraseLength) {
        return const Failure(
          ValidationFailure(
            'Cloud backup passphrase must be at least $minPassphraseLength characters.',
          ),
        );
      }
      return Success(override);
    }
    final stored = await _secureKeyStore.read(cloudPassphraseKey);
    if (stored is Failure<String?>) {
      return Failure(stored.error);
    }
    final value = (stored as Success<String?>).value;
    if (value == null || value.length < minPassphraseLength) {
      return const Failure(
        ValidationFailure(
          'Set an encryption passphrase before uploading a cloud backup.',
        ),
      );
    }
    return Success(value);
  }

  Future<List<String>> _pruneStaleSnapshots({
    required CloudBackupProvider provider,
    required int retentionCount,
    required String keepSnapshotId,
  }) async {
    final listResult = await provider.listSnapshots();
    if (listResult is Failure<List<CloudBackupSnapshot>>) {
      return const [];
    }
    final snapshots = List<CloudBackupSnapshot>.from(
      (listResult as Success<List<CloudBackupSnapshot>>).value,
    )..sort(_compareNewestFirst);

    if (snapshots.length <= retentionCount) {
      return const [];
    }

    final kept = <String>{keepSnapshotId};
    for (final snapshot in snapshots) {
      if (kept.length >= retentionCount) break;
      kept.add(snapshot.id);
    }

    final pruned = <String>[];
    for (final snapshot in snapshots) {
      if (kept.contains(snapshot.id)) continue;
      final deleteResult = await provider.deleteSnapshot(snapshot.id);
      if (deleteResult is Success<void>) {
        pruned.add(snapshot.id);
      }
    }
    return pruned;
  }

  Future<Result<CloudBackupBackend>> _resolveTargetBackend(
    CloudBackupBackend? explicit,
  ) async {
    if (explicit != null && explicit != CloudBackupBackend.none) {
      return Success(explicit);
    }
    final settingsResult = await _settingsStore.load();
    if (settingsResult is Failure<CloudBackupSettings>) {
      return Failure(settingsResult.error);
    }
    final configured =
        (settingsResult as Success<CloudBackupSettings>).value.backend;
    if (configured == CloudBackupBackend.none) {
      return const Failure(
        ValidationFailure('No cloud backup provider is connected.'),
      );
    }
    return Success(configured);
  }

  Future<void> _recordError(
    CloudBackupSettings settings,
    String message,
  ) async {
    await _settingsStore.save(settings.copyWith(lastError: message));
  }

  static bool _isUnmeteredTransport(NetworkTransport transport) =>
      transport == NetworkTransport.wifi ||
      transport == NetworkTransport.ethernet;

  static int _compareNewestFirst(CloudBackupSnapshot a, CloudBackupSnapshot b) {
    final timeCmp = b.createdAt.compareTo(a.createdAt);
    if (timeCmp != 0) return timeCmp;
    return b.id.compareTo(a.id);
  }

  static String _formatBackupFileName(DateTime utc) {
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${utc.year}${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
    return 'vitarca-cloud-$stamp.vabackup';
  }
}
