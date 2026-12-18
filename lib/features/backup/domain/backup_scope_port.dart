/// Platform hooks that keep the OS backup limited to the `auto-backup/` folder.
abstract class BackupScopePort {
  /// Keeps [paths] out of the operating system backup where the platform needs
  /// an explicit flag.
  Future<void> excludeFromBackup(List<String> paths);

  /// Opens the system backup settings and reports whether a screen opened.
  Future<bool> openBackupSettings();
}
