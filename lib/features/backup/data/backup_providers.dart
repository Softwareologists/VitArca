import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/security/security_providers.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/features/backup/data/drift_cloud_backup_settings_store.dart';
import 'package:vitarca/features/backup/data/google_drive_backup_provider.dart';
import 'package:vitarca/features/backup/data/icloud_drive_backup_provider.dart';
import 'package:vitarca/features/backup/data/method_channel_backup_file_port.dart';
import 'package:vitarca/features/backup/data/method_channel_network_status_port.dart';
import 'package:vitarca/features/backup/domain/backup_file_port.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_service.dart';
import 'package:vitarca/features/backup/domain/encrypted_backup_service.dart';
import 'package:vitarca/features/backup/domain/fhir_bundle_service.dart';
import 'package:vitarca/features/profiles/data/profile_providers.dart';

final backupFilePortConcreteProvider = Provider<BackupFilePort>(
  (ref) => MethodChannelBackupFilePort(),
);

final fhirBundleServiceProvider = Provider<FhirBundleService>(
  (ref) => FhirBundleService(
    fhirRepository: ref.watch(fhirRecordRepositoryProvider),
    profileRepository: ref.watch(profileRepositoryProvider),
    attachmentStore: ref.watch(attachmentBlobStoreProvider),
  ),
);

final encryptedBackupServiceProvider = Provider<EncryptedBackupService>(
  (ref) => EncryptedBackupService(
    fhirBundleService: ref.watch(fhirBundleServiceProvider),
    profileRepository: ref.watch(profileRepositoryProvider),
    attachmentStore: ref.watch(attachmentBlobStoreProvider),
    compressionCodec: ref.watch(compressionCodecProvider),
  ),
);

final cloudBackupSettingsStoreProvider = Provider<CloudBackupSettingsStore>(
  (ref) => DriftCloudBackupSettingsStore(ref.watch(appDatabaseProvider)),
);

final networkStatusPortProvider = Provider<NetworkStatusPort>(
  (ref) => MethodChannelNetworkStatusPort(),
);

final googleDriveBackupProvider = Provider<GoogleDriveBackupProvider>(
  (ref) =>
      GoogleDriveBackupProvider(authPort: MethodChannelGoogleDriveAuthPort()),
);

final icloudDriveBackupProvider = Provider<ICloudDriveBackupProvider>(
  (ref) => ICloudDriveBackupProvider(),
);

final cloudBackupServiceProvider = Provider<CloudBackupService>((ref) {
  final service = CloudBackupService(
    encryptedBackupService: ref.watch(encryptedBackupServiceProvider),
    providers: {
      CloudBackupBackend.googleDrive: ref.watch(googleDriveBackupProvider),
      CloudBackupBackend.icloudDrive: ref.watch(icloudDriveBackupProvider),
    },
    settingsStore: ref.watch(cloudBackupSettingsStoreProvider),
    secureKeyStore: ref.watch(secureKeyStoreProvider),
    networkStatusPort: ref.watch(networkStatusPortProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});
