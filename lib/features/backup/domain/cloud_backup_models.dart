import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:vitarca/features/backup/domain/backup_models.dart';

enum CloudBackupBackend {
  none('none', 'Off'),
  googleDrive('google_drive', 'Google Drive'),
  icloudDrive('icloud_drive', 'iCloud Drive');

  const CloudBackupBackend(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static CloudBackupBackend fromWire(String? raw) {
    for (final value in values) {
      if (value.wireValue == raw) return value;
    }
    return CloudBackupBackend.none;
  }
}

/// The cloud services offered on [platform]: Google Drive on Android, iCloud
/// Drive on iOS and macOS, and both elsewhere.
List<CloudBackupBackend> cloudBackendsFor(TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.android => const [CloudBackupBackend.googleDrive],
      TargetPlatform.iOS ||
      TargetPlatform.macOS => const [CloudBackupBackend.icloudDrive],
      _ => const [
        CloudBackupBackend.googleDrive,
        CloudBackupBackend.icloudDrive,
      ],
    };

/// The services in [backends] as one phrase joined by [conjunction], as in
/// "Google Drive or iCloud Drive".
String cloudBackendNames(
  Iterable<CloudBackupBackend> backends, {
  String conjunction = 'or',
}) => backends.map((backend) => backend.label).join(' $conjunction ');

enum CloudBackupSchedule {
  manualOnly('manual_only', 'Manual only', null),
  onDataChange('on_data_change', 'On data change', Duration(seconds: 30)),
  daily('daily', 'Daily', Duration(hours: 24)),
  weekly('weekly', 'Weekly', Duration(days: 7));

  const CloudBackupSchedule(this.wireValue, this.label, this.interval);

  final String wireValue;
  final String label;
  final Duration? interval;

  static CloudBackupSchedule fromWire(String? raw) {
    for (final value in values) {
      if (value.wireValue == raw) return value;
    }
    return CloudBackupSchedule.daily;
  }
}

enum NetworkTransport { wifi, cellular, ethernet, offline, unknown }

enum CloudAutoBackupStatus {
  uploaded,
  skippedDisabled,
  skippedNotConnected,
  skippedNoPassphrase,
  skippedWifiRequired,
  skippedNotDue,
}

class CloudAccountInfo extends Equatable {
  const CloudAccountInfo({
    required this.backend,
    required this.accountLabel,
    this.connectedAt,
  });

  final CloudBackupBackend backend;
  final String accountLabel;
  final DateTime? connectedAt;

  @override
  List<Object?> get props => [backend, accountLabel, connectedAt];
}

class CloudBackupSnapshot extends Equatable {
  const CloudBackupSnapshot({
    required this.id,
    required this.fileName,
    required this.createdAt,
    required this.sizeBytes,
    required this.backend,
    this.sha256,
  });

  final String id;
  final String fileName;
  final DateTime createdAt;
  final int sizeBytes;
  final String? sha256;
  final CloudBackupBackend backend;

  @override
  List<Object?> get props => [
    id,
    fileName,
    createdAt,
    sizeBytes,
    sha256,
    backend,
  ];
}

class CloudBackupSettings extends Equatable {
  const CloudBackupSettings({
    this.backend = CloudBackupBackend.none,
    this.autoBackupEnabled = false,
    this.schedule = CloudBackupSchedule.daily,
    this.wifiOnly = true,
    this.includeAttachments = true,
    this.retentionCount = 5,
    this.lastBackupAt,
    this.lastBackupSnapshotId,
    this.lastError,
    this.accountLabel,
  });

  factory CloudBackupSettings.fromJson(Map<String, Object?> json) {
    final rawRetention = json['retentionCount'];
    final retention = rawRetention is int ? rawRetention.clamp(1, 30) : 5;
    final rawLastBackupAt = json['lastBackupAt'];
    return CloudBackupSettings(
      backend: CloudBackupBackend.fromWire(json['backend'] as String?),
      autoBackupEnabled: json['autoBackupEnabled'] == true,
      schedule: CloudBackupSchedule.fromWire(json['schedule'] as String?),
      wifiOnly: json['wifiOnly'] is bool ? json['wifiOnly']! as bool : true,
      includeAttachments: json['includeAttachments'] is bool
          ? json['includeAttachments']! as bool
          : true,
      retentionCount: retention,
      lastBackupAt: rawLastBackupAt is String
          ? DateTime.tryParse(rawLastBackupAt)?.toUtc()
          : null,
      lastBackupSnapshotId: json['lastBackupSnapshotId'] as String?,
      lastError: json['lastError'] as String?,
      accountLabel: json['accountLabel'] as String?,
    );
  }

  final CloudBackupBackend backend;
  final bool autoBackupEnabled;
  final CloudBackupSchedule schedule;
  final bool wifiOnly;
  final bool includeAttachments;
  final int retentionCount;
  final DateTime? lastBackupAt;
  final String? lastBackupSnapshotId;
  final String? lastError;
  final String? accountLabel;

  bool get isConnected => backend != CloudBackupBackend.none;

  CloudBackupSettings copyWith({
    CloudBackupBackend? backend,
    bool? autoBackupEnabled,
    CloudBackupSchedule? schedule,
    bool? wifiOnly,
    bool? includeAttachments,
    int? retentionCount,
    DateTime? lastBackupAt,
    bool clearLastBackupAt = false,
    String? lastBackupSnapshotId,
    bool clearLastBackupSnapshotId = false,
    String? lastError,
    bool clearLastError = false,
    String? accountLabel,
    bool clearAccountLabel = false,
  }) {
    return CloudBackupSettings(
      backend: backend ?? this.backend,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      schedule: schedule ?? this.schedule,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      includeAttachments: includeAttachments ?? this.includeAttachments,
      retentionCount: (retentionCount ?? this.retentionCount).clamp(1, 30),
      lastBackupAt: clearLastBackupAt
          ? null
          : (lastBackupAt ?? this.lastBackupAt),
      lastBackupSnapshotId: clearLastBackupSnapshotId
          ? null
          : (lastBackupSnapshotId ?? this.lastBackupSnapshotId),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      accountLabel: clearAccountLabel
          ? null
          : (accountLabel ?? this.accountLabel),
    );
  }

  Map<String, Object?> toJson() => {
    'backend': backend.wireValue,
    'autoBackupEnabled': autoBackupEnabled,
    'schedule': schedule.wireValue,
    'wifiOnly': wifiOnly,
    'includeAttachments': includeAttachments,
    'retentionCount': retentionCount.clamp(1, 30),
    if (lastBackupAt != null)
      'lastBackupAt': lastBackupAt!.toUtc().toIso8601String(),
    if (lastBackupSnapshotId != null)
      'lastBackupSnapshotId': lastBackupSnapshotId,
    if (lastError != null) 'lastError': lastError,
    if (accountLabel != null) 'accountLabel': accountLabel,
  };

  @override
  List<Object?> get props => [
    backend,
    autoBackupEnabled,
    schedule,
    wifiOnly,
    includeAttachments,
    retentionCount,
    lastBackupAt,
    lastBackupSnapshotId,
    lastError,
    accountLabel,
  ];
}

class CloudBackupRunSummary extends Equatable {
  const CloudBackupRunSummary({
    required this.snapshot,
    required this.creationResult,
    required this.prunedSnapshotIds,
  });

  final CloudBackupSnapshot snapshot;
  final BackupCreationResult creationResult;
  final List<String> prunedSnapshotIds;

  @override
  List<Object?> get props => [snapshot, creationResult, prunedSnapshotIds];
}

class CloudAutoBackupResult extends Equatable {
  const CloudAutoBackupResult({required this.status, this.runSummary});

  final CloudAutoBackupStatus status;
  final CloudBackupRunSummary? runSummary;

  @override
  List<Object?> get props => [status, runSummary];
}
