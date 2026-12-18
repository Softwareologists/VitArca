import 'package:equatable/equatable.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';

class HealthRecord extends Equatable {
  const HealthRecord({
    required this.typeId,
    required this.platformRecordId,
    required this.time,
    required this.value,
    required this.unit,
    this.endTime,
    this.sourceApp,
    this.clientRecordId,
  });

  final String typeId;
  final String platformRecordId;
  final DateTime time;
  final DateTime? endTime;
  final double value;
  final String unit;
  final String? sourceApp;

  /// Echo of the id VitArca supplied when it wrote this record to the platform.
  final String? clientRecordId;

  /// Reads a record stored by [toJson].
  factory HealthRecord.fromJson(Map<String, Object?> json) => HealthRecord(
    typeId: json['typeId']! as String,
    platformRecordId: json['platformRecordId']! as String,
    time: DateTime.parse(json['time']! as String).toUtc(),
    endTime: switch (json['endTime']) {
      final String raw => DateTime.parse(raw).toUtc(),
      _ => null,
    },
    value: (json['value']! as num).toDouble(),
    unit: json['unit']! as String,
    sourceApp: json['sourceApp'] as String?,
    clientRecordId: json['clientRecordId'] as String?,
  );

  /// The map the platform channels receive for a record, with UTC ISO-8601
  /// times.
  Map<String, Object?> toJson() => {
    'typeId': typeId,
    'platformRecordId': platformRecordId,
    'time': time.toUtc().toIso8601String(),
    if (endTime != null) 'endTime': endTime!.toUtc().toIso8601String(),
    'value': value,
    'unit': unit,
    if (sourceApp != null) 'sourceApp': sourceApp,
    if (clientRecordId != null) 'clientRecordId': clientRecordId,
  };

  @override
  List<Object?> get props => [
    typeId,
    platformRecordId,
    time,
    endTime,
    value,
    unit,
    sourceApp,
    clientRecordId,
  ];
}

class HealthReadRequest extends Equatable {
  const HealthReadRequest({
    required this.platformKey,
    required this.since,
    this.checkpoint,
  });

  final String platformKey;
  final String? checkpoint;

  /// Lower bound for history when there is no usable [checkpoint].
  final DateTime since;

  @override
  List<Object?> get props => [platformKey, checkpoint, since];
}

class HealthReadBatch extends Equatable {
  const HealthReadBatch({
    this.records = const [],
    this.deletedPlatformRecordIds = const [],
    this.nextCheckpoint,
    this.hasMore = false,
    this.checkpointExpired = false,
  });

  final List<HealthRecord> records;
  final List<String> deletedPlatformRecordIds;
  final String? nextCheckpoint;
  final bool hasMore;
  final bool checkpointExpired;

  @override
  List<Object?> get props => [
    records,
    deletedPlatformRecordIds,
    nextCheckpoint,
    hasMore,
    checkpointExpired,
  ];
}

class HealthWriteRequest extends Equatable {
  const HealthWriteRequest({required this.platformKey, required this.records});

  final String platformKey;
  final List<HealthRecord> records;

  @override
  List<Object?> get props => [platformKey, records];
}

class HealthWriteResult extends Equatable {
  const HealthWriteResult({this.writtenClientRecordIds = const []});

  final List<String> writtenClientRecordIds;

  @override
  List<Object?> get props => [writtenClientRecordIds];
}

/// Asks the platform to delete records VitArca wrote, identified by their
/// client record ids.
class HealthDeleteRequest extends Equatable {
  const HealthDeleteRequest({required this.platformKey, required this.records});

  final String platformKey;
  final List<HealthRecord> records;

  @override
  List<Object?> get props => [platformKey, records];
}

class HealthDeleteResult extends Equatable {
  const HealthDeleteResult({this.deletedClientRecordIds = const []});

  final List<String> deletedClientRecordIds;

  @override
  List<Object?> get props => [deletedClientRecordIds];
}

class HealthClinicalBatch extends Equatable {
  const HealthClinicalBatch({
    this.observations = const [],
    this.nextCheckpoint,
  });

  final List<FhirObservation> observations;
  final String? nextCheckpoint;

  @override
  List<Object?> get props => [observations, nextCheckpoint];
}
