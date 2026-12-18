import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/auto_backup_files.dart';
import 'package:vitarca/features/backup/domain/auto_backup_service.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';

/// An in-memory [AutoBackupService] that records what the screen asked for.
class FakeAutoBackupService extends Fake implements AutoBackupService {
  FakeAutoBackupService({
    this.passphraseSet = false,
    this.overAndroidLimit = false,
    this.current,
    List<AutoBackupEntry> earlier = const [],
    this.restoreResult,
  }) : earlier = List.of(earlier);

  bool passphraseSet;
  bool overAndroidLimit;
  AutoBackupEntry? current;
  final List<AutoBackupEntry> earlier;
  Result<BackupRestoreSummary>? restoreResult;
  Completer<void>? restoreGate;
  String? storedPassphrase;
  BackupRestoreMode? restoredMode;
  String? restoredPassphrase;
  int startCount = 0;

  @override
  void start() => startCount++;

  @override
  Future<AutoBackupStatus> status() async => AutoBackupStatus(
    passphraseSet: passphraseSet,
    overAndroidLimit: overAndroidLimit,
    current: current,
    earlier: List.of(earlier),
  );

  @override
  Future<Result<void>> setPassphrase(String passphrase) async {
    storedPassphrase = passphrase;
    passphraseSet = true;
    return const Success(null);
  }

  @override
  Future<Result<BackupRestoreSummary>> restoreEarlier(
    AutoBackupEntry entry,
    String passphrase,
    BackupRestoreMode mode,
  ) async {
    restoredMode = mode;
    restoredPassphrase = passphrase;
    await restoreGate?.future;
    final result =
        restoreResult ?? const Failure(AuthFailure('Incorrect passphrase'));
    if (result is Success<BackupRestoreSummary>) earlier.remove(entry);
    return result;
  }

  @override
  Future<void> deleteCurrent() async => current = null;

  @override
  Future<void> deleteEarlier(AutoBackupEntry entry) async =>
      earlier.remove(entry);
}
