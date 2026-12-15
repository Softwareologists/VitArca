import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';

CloudAccountInfo? parseCloudAccount(
  Map<Object?, Object?> raw, {
  required CloudBackupBackend backend,
  bool allowEmailFallback = false,
}) {
  final label =
      raw['accountLabel'] ?? (allowEmailFallback ? raw['email'] : null);
  if (label is! String || label.trim().isEmpty) return null;
  final connectedRaw = raw['connectedAt'];
  return CloudAccountInfo(
    backend: backend,
    accountLabel: label.trim(),
    connectedAt: connectedRaw is String
        ? DateTime.tryParse(connectedRaw)?.toUtc()
        : null,
  );
}
