import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/features/backup/data/drift_auto_backup_prompt_store.dart';
import 'package:phr/features/backup/data/method_channel_backup_file_port.dart';
import 'package:phr/features/backup/data/method_channel_backup_scope_port.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_prompt_store.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';
import 'package:phr/features/backup/domain/backup_scope_port.dart';

final backupFilePortConcreteProvider = Provider<BackupFilePort>(
  (ref) => MethodChannelBackupFilePort(),
);

final backupScopePortProvider = Provider<BackupScopePort>(
  (ref) => MethodChannelBackupScopePort(),
);

/// The auto-backup folder. The app bootstrap overrides it with a store rooted
/// in the application support directory.
final autoBackupFileStoreProvider = Provider<AutoBackupFileStore>(
  (ref) => throw UnimplementedError(
    'autoBackupFileStoreProvider must be overridden with an AutoBackupFileStore.',
  ),
);

/// Remembers whether the first-import backup prompt has been shown.
final autoBackupPromptStoreProvider = Provider<AutoBackupPromptStore>(
  (ref) => DriftAutoBackupPromptStore(ref.watch(appDatabaseProvider)),
);
