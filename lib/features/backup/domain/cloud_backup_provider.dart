import 'dart:typed_data';

import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';

abstract class CloudBackupProvider {
  CloudBackupBackend get backend;

  Future<Result<bool>> isAvailable();

  Future<Result<CloudAccountInfo?>> currentAccount();

  Future<Result<CloudAccountInfo>> signIn();

  Future<Result<void>> signOut();

  Future<Result<CloudBackupSnapshot>> uploadSnapshot({
    required String fileName,
    required Uint8List encryptedBytes,
    required String sha256,
  });

  Future<Result<List<CloudBackupSnapshot>>> listSnapshots();

  Future<Result<Uint8List>> downloadSnapshot(String snapshotId);

  Future<Result<void>> deleteSnapshot(String snapshotId);
}

abstract class CloudBackupSettingsStore {
  Future<Result<CloudBackupSettings>> load();

  Future<Result<void>> save(CloudBackupSettings settings);
}

abstract class NetworkStatusPort {
  Future<Result<NetworkTransport>> currentTransport();
}
