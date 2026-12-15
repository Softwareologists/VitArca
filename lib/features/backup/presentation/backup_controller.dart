import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/features/backup/domain/backup_file_port.dart';
import 'package:open_health/features/backup/domain/encrypted_backup_service.dart';
import 'package:open_health/features/backup/domain/fhir_bundle_service.dart';

final fhirBundleServicePortProvider = Provider<FhirBundleService>(
  (ref) => throw UnimplementedError(
    'fhirBundleServicePortProvider must be overridden with a FhirBundleService.',
  ),
);

final encryptedBackupServicePortProvider = Provider<EncryptedBackupService>(
  (ref) => throw UnimplementedError(
    'encryptedBackupServicePortProvider must be overridden with an EncryptedBackupService.',
  ),
);

final backupFilePortProvider = Provider<BackupFilePort?>((ref) => null);
