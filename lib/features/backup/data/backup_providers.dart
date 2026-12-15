import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/features/backup/data/drift_cloud_backup_settings_store.dart';
import 'package:vitarca/features/backup/data/google_drive_backup_provider.dart';
import 'package:vitarca/features/backup/data/icloud_drive_backup_provider.dart';
import 'package:vitarca/features/backup/data/method_channel_backup_file_port.dart';
import 'package:vitarca/features/backup/data/method_channel_network_status_port.dart';
import 'package:vitarca/features/backup/domain/backup_file_port.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';
import 'package:vitarca/core/storage/storage_providers.dart';

final backupFilePortConcreteProvider = Provider<BackupFilePort>(
  (ref) => MethodChannelBackupFilePort(),
);

final cloudBackupSettingsStoreProvider = Provider<CloudBackupSettingsStore>(
  (ref) => DriftCloudBackupSettingsStore(ref.watch(appDatabaseProvider)),
);

final networkStatusPortProvider = Provider<NetworkStatusPort>(
  (ref) => MethodChannelNetworkStatusPort(),
);

final googleDriveBackupProvider = Provider<GoogleDriveBackupProvider>((ref) {
  final provider = GoogleDriveBackupProvider(
    authPort: MethodChannelGoogleDriveAuthPort(),
  );
  ref.onDispose(provider.dispose);
  return provider;
});

final icloudDriveBackupProvider = Provider<ICloudDriveBackupProvider>(
  (ref) => ICloudDriveBackupProvider(),
);
