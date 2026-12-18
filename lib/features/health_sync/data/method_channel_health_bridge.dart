import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/health_sync/health_platform_adapter.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/utils/result.dart';

class MethodChannelHealthBridge {
  const MethodChannelHealthBridge(this._channel);

  final MethodChannel _channel;

  Future<Result<HealthPlatformAvailability>> checkAvailability() async {
    try {
      final raw = await _channel.invokeMethod<String>('checkAvailability');
      return switch (raw) {
        'available' => const Success(HealthPlatformAvailability.available),
        'not_installed' => const Success(
          HealthPlatformAvailability.notInstalled,
        ),
        'update_required' => const Success(
          HealthPlatformAvailability.updateRequired,
        ),
        'unsupported' ||
        null => const Success(HealthPlatformAvailability.unsupported),
        _ => Failure(
          ParsingFailure('Unknown health platform availability state: $raw'),
        ),
      };
    } on MissingPluginException {
      return const Success(HealthPlatformAvailability.unsupported);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to check health platform availability.',
          cause: error,
        ),
      );
    }
  }

  Future<Result<HealthPermissionSet>> grantedPermissions(
    HealthPermissionSet requested,
  ) {
    return _invokePermissions('grantedPermissions', requested);
  }

  Future<Result<HealthPermissionSet>> requestPermissions(
    HealthPermissionSet requested,
  ) {
    return _invokePermissions('requestPermissions', requested);
  }

  Future<Result<HealthPermissionSet>> _invokePermissions(
    String method,
    HealthPermissionSet requested,
  ) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(method, {
        'read': requested.read.toList(),
        'write': requested.write.toList(),
      });
      if (raw == null) {
        return const Success(HealthPermissionSet.none);
      }
      return Success(
        HealthPermissionSet(
          read: _stringSet(raw['read']),
          write: _stringSet(raw['write']),
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Health platform permissions are unavailable.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(_mapPlatformException(error, 'Permission call failed.'));
    }
  }

  Future<Result<HealthReadBatch>> read(HealthReadRequest request) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('read', {
        'platformKey': request.platformKey,
        'checkpoint': request.checkpoint,
        'since': request.since.toUtc().toIso8601String(),
      });
      if (raw == null) {
        return const Success(HealthReadBatch());
      }
      final rawRecords = raw['records'];
      final records = <HealthRecord>[];
      if (rawRecords != null) {
        if (rawRecords is! List) {
          return const Failure(
            ParsingFailure(
              'Health platform read payload "records" must be a list.',
            ),
          );
        }
        for (final item in rawRecords) {
          if (item is! Map<Object?, Object?>) {
            return const Failure(
              ParsingFailure('Health record entry must be a map.'),
            );
          }
          final parsed = _parseRecord(item);
          if (parsed is Failure<HealthRecord>) {
            return Failure(parsed.error);
          }
          records.add((parsed as Success<HealthRecord>).value);
        }
      }

      final deletedIds = _stringList(raw['deletedPlatformRecordIds']);
      final nextCheckpoint = raw['nextCheckpoint'];
      if (nextCheckpoint != null && nextCheckpoint is! String) {
        return const Failure(
          ParsingFailure('Health read "nextCheckpoint" must be a string.'),
        );
      }
      return Success(
        HealthReadBatch(
          records: records,
          deletedPlatformRecordIds: deletedIds,
          nextCheckpoint: nextCheckpoint as String?,
          hasMore: raw['hasMore'] == true,
          checkpointExpired: raw['checkpointExpired'] == true,
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Health platform reading is unavailable.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        _mapPlatformException(error, 'Failed to read health data.'),
      );
    }
  }

  Future<Result<HealthWriteResult>> write(HealthWriteRequest request) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('write', {
        'platformKey': request.platformKey,
        'records': [for (final record in request.records) record.toJson()],
      });
      if (raw == null) {
        return const Success(HealthWriteResult());
      }
      return Success(
        HealthWriteResult(
          writtenClientRecordIds: _stringList(raw['writtenClientRecordIds']),
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Health platform writing is unavailable.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        _mapPlatformException(error, 'Failed to write health data.'),
      );
    }
  }

  Future<Result<HealthDeleteResult>> delete(HealthDeleteRequest request) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('delete', {
        'platformKey': request.platformKey,
        'records': [for (final record in request.records) record.toJson()],
      });
      if (raw == null) {
        return const Success(HealthDeleteResult());
      }
      return Success(
        HealthDeleteResult(
          deletedClientRecordIds: _stringList(raw['deletedClientRecordIds']),
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Health platform deleting is unavailable.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        _mapPlatformException(error, 'Failed to delete health data.'),
      );
    }
  }

  Future<Result<HealthClinicalBatch>> readClinical({
    required String hookId,
    required String profileId,
    String? checkpoint,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'readClinical',
        {'hookId': hookId, 'profileId': profileId, 'checkpoint': checkpoint},
      );
      if (raw == null) {
        return const Success(HealthClinicalBatch());
      }
      final rawObservations = raw['observations'];
      final observations = <FhirObservation>[];
      if (rawObservations != null) {
        if (rawObservations is! List) {
          return const Failure(
            ParsingFailure(
              'Clinical batch payload "observations" must be a list.',
            ),
          );
        }
        for (final item in rawObservations) {
          if (item is! Map<Object?, Object?>) {
            return const Failure(
              ParsingFailure('Clinical observation entry must be a map.'),
            );
          }
          final map = _deepStringKeyedMap(item);
          map.putIfAbsent('resourceType', () => 'Observation');
          map.putIfAbsent(
            'subject',
            () => <String, Object?>{'reference': 'Patient/$profileId'},
          );
          try {
            final observation = FhirObservation.fromJson(map);
            if (observation.patientId != profileId) {
              return Failure(
                ParsingFailure(
                  'Clinical observation ${observation.id} belongs to '
                  '${observation.patientId}, expected $profileId.',
                ),
              );
            }
            observations.add(observation);
          } catch (error) {
            return Failure(
              ParsingFailure(
                'Malformed clinical observation payload: $error',
                cause: error,
              ),
            );
          }
        }
      }
      final nextCheckpoint = raw['nextCheckpoint'];
      if (nextCheckpoint != null && nextCheckpoint is! String) {
        return const Failure(
          ParsingFailure('Clinical batch "nextCheckpoint" must be a string.'),
        );
      }
      return Success(
        HealthClinicalBatch(
          observations: observations,
          nextCheckpoint: nextCheckpoint as String?,
        ),
      );
    } on MissingPluginException {
      return const Success(HealthClinicalBatch());
    } on PlatformException catch (error) {
      if (error.code == 'UNSUPPORTED') {
        return const Success(HealthClinicalBatch());
      }
      return Failure(
        _mapPlatformException(error, 'Failed to read clinical records.'),
      );
    }
  }

  static Result<HealthRecord> _parseRecord(Map<Object?, Object?> raw) {
    final typeId = raw['typeId'];
    final platformRecordId = raw['platformRecordId'];
    final timeRaw = raw['time'];
    final valueRaw = raw['value'];
    final unit = raw['unit'];
    if (typeId is! String ||
        typeId.isEmpty ||
        platformRecordId is! String ||
        platformRecordId.isEmpty ||
        timeRaw is! String ||
        valueRaw is! num ||
        unit is! String ||
        unit.isEmpty) {
      return const Failure(
        ParsingFailure(
          'Health record requires typeId, platformRecordId, time, value, and unit.',
        ),
      );
    }
    final parsedTime = DateTime.tryParse(timeRaw);
    if (parsedTime == null) {
      return Failure(ParsingFailure('Invalid health record time: $timeRaw'));
    }
    DateTime? parsedEndTime;
    final endTimeRaw = raw['endTime'];
    if (endTimeRaw != null) {
      if (endTimeRaw is! String) {
        return const Failure(
          ParsingFailure('Health record endTime must be an ISO-8601 string.'),
        );
      }
      parsedEndTime = DateTime.tryParse(endTimeRaw);
      if (parsedEndTime == null) {
        return Failure(
          ParsingFailure('Invalid health record endTime: $endTimeRaw'),
        );
      }
    }
    final sourceApp = raw['sourceApp'];
    final clientRecordId = raw['clientRecordId'];
    if ((sourceApp != null && sourceApp is! String) ||
        (clientRecordId != null && clientRecordId is! String)) {
      return const Failure(
        ParsingFailure(
          'Health record sourceApp/clientRecordId must be strings.',
        ),
      );
    }
    return Success(
      HealthRecord(
        typeId: typeId,
        platformRecordId: platformRecordId,
        time: parsedTime.toUtc(),
        endTime: parsedEndTime?.toUtc(),
        value: valueRaw.toDouble(),
        unit: unit,
        sourceApp: sourceApp as String?,
        clientRecordId: clientRecordId as String?,
      ),
    );
  }

  static AppFailure _mapPlatformException(
    PlatformException error,
    String fallbackMessage,
  ) {
    final code = error.code.toUpperCase();
    if (code == 'PERMISSION_DENIED' ||
        code == 'SECURITY_EXCEPTION' ||
        code == 'AUTH_DENIED') {
      return AuthFailure(error.message ?? fallbackMessage, cause: error);
    }
    return PlatformFailure(error.message ?? fallbackMessage, cause: error);
  }

  static Set<String> _stringSet(Object? raw) {
    if (raw is! List) return const {};
    return {
      for (final item in raw)
        if (item is String) item,
    };
  }

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is String) item,
    ];
  }

  static Map<String, Object?> _deepStringKeyedMap(Map<Object?, Object?> raw) {
    return {
      for (final entry in raw.entries)
        if (entry.key is String) entry.key! as String: _deepValue(entry.value),
    };
  }

  static Object? _deepValue(Object? value) {
    if (value is Map<Object?, Object?>) {
      return _deepStringKeyedMap(value);
    }
    if (value is List) {
      return [for (final item in value) _deepValue(item)];
    }
    return value;
  }
}
