import 'package:flutter/services.dart';
import 'package:vitarca/features/backup/domain/backup_scope_port.dart';

class MethodChannelBackupScopePort implements BackupScopePort {
  MethodChannelBackupScopePort({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/backup_scope');

  final MethodChannel _channel;

  @override
  Future<void> excludeFromBackup(List<String> paths) async {
    try {
      await _channel.invokeMethod<void>('excludeFromBackup', {'paths': paths});
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<bool> openBackupSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openBackupSettings') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
