import 'dart:typed_data';

/// One backup file kept in the auto-backup folder. [createdAt] is when the
/// backup was made, or null when its date sidecar is missing or unreadable.
class AutoBackupEntry {
  const AutoBackupEntry({
    required this.path,
    required this.createdAt,
    required this.sizeBytes,
  });

  final String path;

  final DateTime? createdAt;
  final int sizeBytes;
}

/// Keeps the current backup, earlier backups and their date sidecars on disk.
abstract class AutoBackupFileStore {
  /// The current backup, or null when there is none.
  Future<AutoBackupEntry?> current();

  /// Earlier backups, newest first.
  Future<List<AutoBackupEntry>> earlier();

  Future<Uint8List> read(AutoBackupEntry entry);

  /// Replaces the current backup and its sidecar with [bytes] made at
  /// [createdAt].
  Future<void> writeCurrent(Uint8List bytes, DateTime createdAt);

  /// Turns the current backup into an earlier backup, if there is one.
  Future<void> setCurrentAside();

  /// Deletes [entry] together with its sidecar.
  Future<void> delete(AutoBackupEntry entry);

  /// Size of every file in the auto-backup folder, backups and sidecars.
  Future<int> totalBytes();

  /// Deletes the oldest earlier backups until [totalBytes] is at most
  /// [maxBytes]. Never touches the current backup.
  Future<void> pruneEarlierTo(int maxBytes);
}
