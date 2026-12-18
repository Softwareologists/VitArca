/// Remembers whether the "set up backup" prompt has been shown.
abstract class AutoBackupPromptStore {
  Future<bool> wasShown();

  Future<void> markShown();
}
