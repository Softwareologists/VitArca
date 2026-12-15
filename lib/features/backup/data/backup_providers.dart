import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/features/backup/data/method_channel_backup_file_port.dart';
import 'package:vitarca/features/backup/domain/backup_file_port.dart';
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
