import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';

class ICloudDriveBackupProvider implements CloudBackupProvider {
  ICloudDriveBackupProvider({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/cloud_backup');

  final MethodChannel _channel;

  @override
  CloudBackupBackend get backend => CloudBackupBackend.icloudDrive;

  @override
  Future<Result<bool>> isAvailable() async {
    try {
      final available = await _channel.invokeMethod<bool>('icloudIsAvailable');
      return Success(available ?? false);
    } on MissingPluginException {
      return const Success(false);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'iCloud Drive availability check failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'icloudCurrentAccount',
      );
      if (raw == null) return const Success(null);
      return Success(_parseAccount(raw));
    } on MissingPluginException {
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Failed to inspect iCloud account.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CloudAccountInfo>> signIn() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'icloudSignIn',
      );
      if (raw == null) {
        return const Failure(
          AuthFailure(
            'iCloud Drive is unavailable. Enable iCloud Drive in system settings.',
          ),
        );
      }
      final account = _parseAccount(raw);
      if (account == null) {
        return const Failure(
          AuthFailure('iCloud Drive did not return an active account.'),
        );
      }
      return Success(account);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'iCloud Drive is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Failed to connect iCloud Drive.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> signOut() async {
    try {
      await _channel.invokeMethod<void>('icloudSignOut');
      return const Success(null);
    } on MissingPluginException {
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to disconnect iCloud Drive.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CloudBackupSnapshot>> uploadSnapshot({
    required String fileName,
    required Uint8List encryptedBytes,
    required String sha256,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'icloudUploadSnapshot',
        {
          'fileName': fileName,
          'encryptedBytes': encryptedBytes,
          'sha256': sha256,
        },
      );
      if (raw == null) {
        return const Failure(
          NetworkFailure('iCloud Drive upload returned an empty response.'),
        );
      }
      final snapshot = _parseSnapshot(
        raw,
        fallbackFileName: fileName,
        fallbackSize: encryptedBytes.length,
        fallbackSha: sha256,
      );
      if (snapshot == null) {
        return const Failure(
          ParsingFailure('Malformed iCloud snapshot metadata.'),
        );
      }
      return Success(snapshot);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'iCloud Drive is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        NetworkFailure(
          error.message ?? 'iCloud Drive upload failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<CloudBackupSnapshot>>> listSnapshots() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
        'icloudListSnapshots',
      );
      if (raw == null) return const Success([]);
      final snapshots = <CloudBackupSnapshot>[];
      for (final item in raw) {
        if (item is! Map<Object?, Object?>) continue;
        final parsed = _parseSnapshot(item);
        if (parsed != null) snapshots.add(parsed);
      }
      return Success(snapshots);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'iCloud Drive is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        NetworkFailure(
          error.message ?? 'Failed to list iCloud backups.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<Uint8List>> downloadSnapshot(String snapshotId) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'icloudDownloadSnapshot',
        {'snapshotId': snapshotId},
      );
      if (bytes == null) {
        return const Failure(
          NetworkFailure('iCloud Drive backup file was not found.'),
        );
      }
      return Success(bytes);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'iCloud Drive is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        NetworkFailure(
          error.message ?? 'Failed to download iCloud backup.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteSnapshot(String snapshotId) async {
    try {
      await _channel.invokeMethod<void>('icloudDeleteSnapshot', {
        'snapshotId': snapshotId,
      });
      return const Success(null);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'iCloud Drive is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        NetworkFailure(
          error.message ?? 'Failed to delete iCloud backup.',
          cause: error,
        ),
      );
    }
  }

  static CloudAccountInfo? _parseAccount(Map<Object?, Object?> raw) {
    final label = raw['accountLabel'];
    if (label is! String || label.trim().isEmpty) return null;
    final connectedRaw = raw['connectedAt'];
    return CloudAccountInfo(
      backend: CloudBackupBackend.icloudDrive,
      accountLabel: label.trim(),
      connectedAt: connectedRaw is String
          ? DateTime.tryParse(connectedRaw)?.toUtc()
          : null,
    );
  }

  static CloudBackupSnapshot? _parseSnapshot(
    Map<Object?, Object?> raw, {
    String? fallbackFileName,
    int? fallbackSize,
    String? fallbackSha,
  }) {
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final fileName = raw['fileName'] is String
        ? raw['fileName']! as String
        : (fallbackFileName ?? id);
    final rawSize = raw['sizeBytes'];
    final sizeBytes = rawSize is int ? rawSize : (fallbackSize ?? 0);
    final rawCreated = raw['createdAt'];
    final createdAt = rawCreated is String
        ? (DateTime.tryParse(rawCreated)?.toUtc() ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();
    final sha = raw['sha256'] is String
        ? raw['sha256']! as String
        : fallbackSha;
    return CloudBackupSnapshot(
      id: id,
      fileName: fileName,
      createdAt: createdAt,
      sizeBytes: sizeBytes,
      sha256: sha,
      backend: CloudBackupBackend.icloudDrive,
    );
  }
}
