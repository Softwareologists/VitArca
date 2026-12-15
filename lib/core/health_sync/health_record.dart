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
