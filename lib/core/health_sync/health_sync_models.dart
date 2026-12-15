import 'package:equatable/equatable.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_platform_adapter.dart';

enum HealthSyncStepStatus { synced, permissionRequired, failed }

class HealthSyncStepReport extends Equatable {
  const HealthSyncStepReport({
    required this.platformKey,
    required this.direction,
    required this.status,
    this.imported = 0,
    this.updated = 0,
    this.duplicatesSkipped = 0,
    this.echoesSkipped = 0,
    this.deleted = 0,
    this.exported = 0,
    this.failure,
  });

  final String platformKey;
  final HealthSyncDirection direction;
  final HealthSyncStepStatus status;
  final int imported;
  final int updated;
  final int duplicatesSkipped;
  final int echoesSkipped;
  final int deleted;
  final int exported;
  final AppFailure? failure;

  @override
  List<Object?> get props => [
    platformKey,
    direction,
    status,
    imported,
    updated,
    duplicatesSkipped,
    echoesSkipped,
    deleted,
    exported,
    failure,
  ];
}

class HealthSyncReport extends Equatable {
  const HealthSyncReport({
    required this.profileId,
    required this.platform,
    required this.availability,
    required this.startedAt,
    required this.finishedAt,
    this.steps = const [],
  });

  final String profileId;
  final HealthPlatform platform;
  final HealthPlatformAvailability availability;
  final DateTime startedAt;
  final DateTime finishedAt;
  final List<HealthSyncStepReport> steps;

  int _sum(int Function(HealthSyncStepReport step) pick) =>
      steps.fold(0, (total, step) => total + pick(step));

  int get imported => _sum((s) => s.imported);
  int get updated => _sum((s) => s.updated);
  int get duplicatesSkipped =>
      _sum((s) => s.duplicatesSkipped + s.echoesSkipped);
  int get deleted => _sum((s) => s.deleted);
  int get exported => _sum((s) => s.exported);

  List<HealthSyncStepReport> get issues => steps
      .where((s) => s.status != HealthSyncStepStatus.synced)
      .toList(growable: false);

  HealthSyncStepReport? stepFor(
    String platformKey,
    HealthSyncDirection direction,
  ) {
    for (final step in steps) {
      if (step.platformKey == platformKey && step.direction == direction) {
        return step;
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [
    profileId,
    platform,
    availability,
    startedAt,
    finishedAt,
    steps,
  ];
}

class HealthSyncSummary extends Equatable {
  const HealthSyncSummary({
    required this.finishedAt,
    required this.availability,
    this.imported = 0,
    this.updated = 0,
    this.exported = 0,
    this.deleted = 0,
    this.duplicatesSkipped = 0,
    this.issueCount = 0,
  });

  factory HealthSyncSummary.fromReport(HealthSyncReport report) {
    return HealthSyncSummary(
      finishedAt: report.finishedAt,
      availability: report.availability,
      imported: report.imported,
      updated: report.updated,
      exported: report.exported,
      deleted: report.deleted,
      duplicatesSkipped: report.duplicatesSkipped,
      issueCount: report.issues.length,
    );
  }

  final DateTime finishedAt;
  final HealthPlatformAvailability availability;
  final int imported;
  final int updated;
  final int exported;
  final int deleted;
  final int duplicatesSkipped;
  final int issueCount;

  Map<String, Object?> toJson() => {
    'finishedAt': finishedAt.toUtc().toIso8601String(),
    'availability': availability.name,
    'imported': imported,
    'updated': updated,
    'exported': exported,
    'deleted': deleted,
    'duplicatesSkipped': duplicatesSkipped,
    'issueCount': issueCount,
  };

  static HealthSyncSummary fromJson(Map<String, Object?> json) {
    return HealthSyncSummary(
      finishedAt: DateTime.parse(json['finishedAt']! as String),
      availability: HealthPlatformAvailability.values.byName(
        json['availability']! as String,
      ),
      imported: json['imported']! as int,
      updated: json['updated']! as int,
      exported: json['exported']! as int,
      deleted: json['deleted']! as int,
      duplicatesSkipped: json['duplicatesSkipped']! as int,
      issueCount: json['issueCount']! as int,
    );
  }

  @override
  List<Object?> get props => [
    finishedAt,
    availability,
    imported,
    updated,
    exported,
    deleted,
    duplicatesSkipped,
    issueCount,
  ];
}
