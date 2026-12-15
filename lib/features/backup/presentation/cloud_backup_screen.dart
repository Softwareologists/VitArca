import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/design_tokens.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_controller.dart';

class CloudBackupScreen extends ConsumerStatefulWidget {
  const CloudBackupScreen({super.key, this.onDataImported});

  final Future<void> Function()? onDataImported;

  @override
  ConsumerState<CloudBackupScreen> createState() => _CloudBackupScreenState();
}

class _CloudBackupScreenState extends ConsumerState<CloudBackupScreen> {
  final _passphraseController = TextEditingController();
  final _confirmPassphraseController = TextEditingController();
  bool _obscurePassphrase = true;

  @override
  void dispose() {
    _passphraseController.dispose();
    _confirmPassphraseController.dispose();
    super.dispose();
  }

  Future<void> _savePassphrase(CloudBackupController controller) async {
    final pass = _passphraseController.text;
    final confirm = _confirmPassphraseController.text;
    if (pass != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup passphrases do not match.')),
      );
      return;
    }
    await controller.savePassphrase(pass);
    if (!mounted) return;
    final current = ref.read(cloudBackupControllerProvider).valueOrNull;
    if (current != null && !current.statusIsError) {
      _passphraseController.clear();
      _confirmPassphraseController.clear();
    }
  }

  Future<void> _promptRestoreSnapshot(
    CloudBackupSnapshot snapshot,
    CloudBackupController controller,
  ) async {
    final choice =
        await showDialog<({String passphrase, BackupRestoreMode mode})>(
          context: context,
          builder: (_) => _RestoreSnapshotDialog(snapshot: snapshot),
        );

    if (choice == null || !mounted) return;
    final result = await controller.restoreSnapshot(
      snapshot: snapshot,
      passphrase: choice.passphrase,
      mode: choice.mode,
    );
    if (result is Success<BackupRestoreSummary> &&
        widget.onDataImported != null) {
      await widget.onDataImported!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final stateAsync = ref.watch(cloudBackupControllerProvider);
    final controller = ref.read(cloudBackupControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloud Auto-Backup'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: stateAsync.valueOrNull?.isBusy == true
                ? null
                : controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: stateAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Failed to load cloud backup settings: $error'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: controller.refresh,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (ui) {
          final settings = ui.settings;
          final busy = ui.isBusy;

          return ListView(
            padding: EdgeInsets.fromLTRB(
              layout.pageHorizontalPadding,
              12,
              layout.pageHorizontalPadding,
              32,
            ),
            children: [
              Card(
                color: clinical.tonalCard,
                child: Padding(
                  padding: EdgeInsets.all(layout.cardPadding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.verified_user_outlined, color: colors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Zero-Knowledge Encryption',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Your records are compressed and encrypted on-device with AES-256-GCM before upload. Google Drive and iCloud never see your passphrase or health data.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (ui.statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('cloud_backup_status_banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ui.statusIsError
                        ? clinical.alertBg
                        : clinical.normalBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: ui.statusIsError
                          ? clinical.alertFg
                          : clinical.normalFg,
                    ),
                  ),
                  child: Text(
                    ui.statusMessage!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: ui.statusIsError
                          ? clinical.alertFg
                          : clinical.normalFg,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              const _SectionTitle(title: 'Cloud Storage Provider'),
              Card(
                child: Column(
                  children: [
                    _ProviderRow(
                      key: const ValueKey('cloud_provider_google_drive'),
                      icon: Icons.add_to_drive_rounded,
                      title: 'Google Drive',
                      subtitle:
                          settings.backend == CloudBackupBackend.googleDrive
                          ? 'Connected as ${settings.accountLabel ?? "Google account"} (Private appDataFolder)'
                          : 'Private hidden app folder in your Google Drive',
                      connected:
                          settings.backend == CloudBackupBackend.googleDrive,
                      available:
                          ui.availableBackends[CloudBackupBackend
                              .googleDrive] ??
                          false,
                      busy: busy,
                      onConnect: () => controller.connectBackend(
                        CloudBackupBackend.googleDrive,
                      ),
                      onDisconnect: controller.disconnectBackend,
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    _ProviderRow(
                      key: const ValueKey('cloud_provider_icloud_drive'),
                      icon: Icons.cloud_done_outlined,
                      title: 'iCloud Drive',
                      subtitle:
                          settings.backend == CloudBackupBackend.icloudDrive
                          ? 'Connected (${settings.accountLabel ?? "iCloud"})'
                          : 'Private app container in your Apple iCloud Drive',
                      connected:
                          settings.backend == CloudBackupBackend.icloudDrive,
                      available:
                          ui.availableBackends[CloudBackupBackend
                              .icloudDrive] ??
                          false,
                      busy: busy,
                      onConnect: () => controller.connectBackend(
                        CloudBackupBackend.icloudDrive,
                      ),
                      onDisconnect: controller.disconnectBackend,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const _SectionTitle(title: 'Encryption Passphrase'),
              Card(
                child: Padding(
                  padding: EdgeInsets.all(layout.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ui.hasPassphrase
                                  ? 'Auto-backup passphrase configured'
                                  : 'Set a passphrase for cloud backups',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ui.hasPassphrase
                                  ? clinical.normalBg
                                  : clinical.reviewBg,
                              borderRadius: BorderRadius.circular(
                                layout.chipRadius,
                              ),
                            ),
                            child: Text(
                              ui.hasPassphrase ? 'Ready' : 'Required',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: ui.hasPassphrase
                                    ? clinical.normalFg
                                    : clinical.reviewFg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Stored only in your device keystore so background auto-backups can encrypt without prompting. You will need this passphrase to restore on a new phone.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('cloud_passphrase_field'),
                        controller: _passphraseController,
                        obscureText: _obscurePassphrase,
                        decoration: InputDecoration(
                          labelText: ui.hasPassphrase
                              ? 'New passphrase (min 8 characters)'
                              : 'Passphrase (min 8 characters)',
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassphrase
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassphrase = !_obscurePassphrase,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('cloud_confirm_passphrase_field'),
                        controller: _confirmPassphraseController,
                        obscureText: _obscurePassphrase,
                        decoration: const InputDecoration(
                          labelText: 'Confirm passphrase',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        key: const ValueKey('cloud_save_passphrase_button'),
                        onPressed: busy
                            ? null
                            : () => _savePassphrase(controller),
                        child: Text(
                          ui.hasPassphrase
                              ? 'Update Passphrase'
                              : 'Save Passphrase',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const _SectionTitle(title: 'Auto-Backup Schedule & Policy'),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile.adaptive(
                      key: const ValueKey('cloud_auto_backup_switch'),
                      title: const Text('Automatic Cloud Backup'),
                      subtitle: const Text(
                        'Periodically upload encrypted snapshots in the background',
                      ),
                      value: settings.autoBackupEnabled,
                      onChanged: busy || !settings.isConnected
                          ? null
                          : (enabled) => controller.updateSettings(
                              settings.copyWith(autoBackupEnabled: enabled),
                            ),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Frequency',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final schedule in CloudBackupSchedule.values)
                                ChoiceChip(
                                  label: Text(schedule.label),
                                  selected: settings.schedule == schedule,
                                  onSelected: busy
                                      ? null
                                      : (_) => controller.updateSettings(
                                          settings.copyWith(schedule: schedule),
                                        ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    SwitchListTile.adaptive(
                      key: const ValueKey('cloud_wifi_only_switch'),
                      title: const Text('Wi-Fi Only'),
                      subtitle: const Text(
                        'Wait for Wi-Fi or Ethernet before auto-uploading',
                      ),
                      value: settings.wifiOnly,
                      onChanged: busy
                          ? null
                          : (wifiOnly) => controller.updateSettings(
                              settings.copyWith(wifiOnly: wifiOnly),
                            ),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    SwitchListTile.adaptive(
                      key: const ValueKey('cloud_include_pdfs_switch'),
                      title: const Text('Include Original PDFs'),
                      subtitle: const Text(
                        'Embed retained source PDFs inside encrypted cloud backups',
                      ),
                      value: settings.includeAttachments,
                      onChanged: busy
                          ? null
                          : (include) => controller.updateSettings(
                              settings.copyWith(includeAttachments: include),
                            ),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Rolling Retention',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Keep newest encrypted snapshots and prune older ones',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          DropdownButton<int>(
                            key: const ValueKey('cloud_retention_dropdown'),
                            value:
                                [3, 5, 10, 15].contains(settings.retentionCount)
                                ? settings.retentionCount
                                : 5,
                            items: const [
                              DropdownMenuItem(value: 3, child: Text('Keep 3')),
                              DropdownMenuItem(value: 5, child: Text('Keep 5')),
                              DropdownMenuItem(
                                value: 10,
                                child: Text('Keep 10'),
                              ),
                              DropdownMenuItem(
                                value: 15,
                                child: Text('Keep 15'),
                              ),
                            ],
                            onChanged: busy
                                ? null
                                : (count) {
                                    if (count != null) {
                                      controller.updateSettings(
                                        settings.copyWith(
                                          retentionCount: count,
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('cloud_backup_now_button'),
                onPressed: busy || !settings.isConnected || !ui.hasPassphrase
                    ? null
                    : controller.backupNow,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_upload_outlined),
                label: Text(busy ? 'Working...' : 'Back Up Now'),
              ),
              if (settings.lastBackupAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Last cloud backup: ${_formatTimestamp(settings.lastBackupAt!)}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 20),
              _SectionTitle(title: 'Cloud Snapshots (${ui.snapshots.length})'),
              if (!settings.isConnected)
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(layout.cardPadding),
                    child: Text(
                      'Connect a cloud provider above to view and restore encrypted snapshots.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                )
              else if (ui.snapshots.isEmpty)
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(layout.cardPadding),
                    child: Text(
                      'No encrypted snapshots found in ${settings.backend.label} yet.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < ui.snapshots.length; i++) ...[
                        if (i > 0)
                          Divider(height: 1, color: colors.outlineVariant),
                        _SnapshotTile(
                          snapshot: ui.snapshots[i],
                          busy: busy,
                          onRestore: () => _promptRestoreSnapshot(
                            ui.snapshots[i],
                            controller,
                          ),
                          onDelete: () =>
                              controller.deleteSnapshot(ui.snapshots[i]),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _formatTimestamp(DateTime utc) {
    final local = utc.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          letterSpacing: 0.7,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.connected,
    required this.available,
    required this.busy,
    required this.onConnect,
    required this.onDisconnect,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool connected;
  final bool available;
  final bool busy;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: connected ? colors.primaryContainer : clinical.tonalCard,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              color: connected ? colors.onPrimaryContainer : colors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (connected)
            OutlinedButton(
              onPressed: busy ? null : onDisconnect,
              child: const Text('Disconnect'),
            )
          else
            FilledButton.tonal(
              onPressed: busy || !available ? null : onConnect,
              child: Text(available ? 'Connect' : 'Unavailable'),
            ),
        ],
      ),
    );
  }
}

class _SnapshotTile extends StatelessWidget {
  const _SnapshotTile({
    required this.snapshot,
    required this.busy,
    required this.onRestore,
    required this.onDelete,
  });

  final CloudBackupSnapshot snapshot;
  final bool busy;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kb = (snapshot.sizeBytes / 1024).toStringAsFixed(1);
    final local = snapshot.createdAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final dateStr =
        '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';

    return ListTile(
      leading: const Icon(Icons.lock_outline_rounded),
      title: Text(
        snapshot.fileName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text('$dateStr · $kb KB · ${snapshot.backend.label}'),
      trailing: Wrap(
        spacing: 4,
        children: [
          TextButton(
            onPressed: busy ? null : onRestore,
            child: const Text('Restore'),
          ),
          IconButton(
            tooltip: 'Delete snapshot',
            onPressed: busy ? null : onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class _RestoreSnapshotDialog extends StatefulWidget {
  const _RestoreSnapshotDialog({required this.snapshot});

  final CloudBackupSnapshot snapshot;

  @override
  State<_RestoreSnapshotDialog> createState() => _RestoreSnapshotDialogState();
}

class _RestoreSnapshotDialogState extends State<_RestoreSnapshotDialog> {
  final _passController = TextEditingController();
  BackupRestoreMode _mode = BackupRestoreMode.mergeOverwrite;
  bool _obscure = true;

  @override
  void dispose() {
    _passController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restore Cloud Backup'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Snapshot: ${widget.snapshot.fileName}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('cloud_restore_passphrase_field'),
              controller: _passController,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Backup passphrase',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BackupRestoreMode>(
              initialValue: _mode,
              decoration: const InputDecoration(labelText: 'Restore mode'),
              items: [
                for (final item in BackupRestoreMode.values)
                  DropdownMenuItem(value: item, child: Text(item.label)),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _mode = value);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('cloud_restore_confirm_button'),
          onPressed: () =>
              Navigator.of(context)
                  .pop((passphrase: _passController.text, mode: _mode)),
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
