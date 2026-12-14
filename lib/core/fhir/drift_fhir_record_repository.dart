import 'package:drift/drift.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_record_repository.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/utils/result.dart';

class DriftFhirRecordRepository implements FhirRecordRepository {
  DriftFhirRecordRepository({
    required this._db,
    required this._payloadCodec,
    required this._normalizer,
  });

  final AppDatabase _db;
  final CompressedPayloadCodec _payloadCodec;
  final MetricNormalizer _normalizer;

  @override
  Future<Result<void>> savePatient(FhirPatient patient) async {
    final encoded = await _payloadCodec.encodeJson(patient.toJson());
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final payload = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      await _db
          .into(_db.profiles)
          .insertOnConflictUpdate(
            ProfilesCompanion.insert(
              id: patient.id,
              displayName: patient.displayName,
              birthDate: Value(patient.birthDate),
              fhirPayload: payload,
              createdAt: now,
              updatedAt: now,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save patient: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<FhirPatient?>> getPatient(String patientId) async {
    try {
      final row = await (_db.select(
        _db.profiles,
      )..where((p) => p.id.equals(patientId))).getSingleOrNull();
      if (row == null) return const Success(null);

      final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
      if (decoded is Failure<Map<String, Object?>>) {
        return Failure(decoded.error);
      }
      final json = (decoded as Success<Map<String, Object?>>).value;
      return Success(FhirPatient.fromJson(json));
    } catch (error) {
      return Failure(
        StorageFailure('Failed to load patient: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> saveDiagnosticReport({
    required FhirDiagnosticReport report,
    required List<FhirObservation> observations,
  }) async {
    final encodedReport = await _payloadCodec.encodeJson(report.toJson());
    if (encodedReport is Failure<Uint8List>) {
      return Failure(encodedReport.error);
    }
    final reportBlob = (encodedReport as Success<Uint8List>).value;

    final preparedObservations = <(_NormalizedRow, Uint8List)>[];
    for (final obs in observations) {
      final scoped = obs.reportId == report.id
          ? obs
          : FhirObservation(
              id: obs.id,
              patientId: obs.patientId,
              reportId: report.id,
              code: obs.code,
              effectiveDateTime: obs.effectiveDateTime,
              valueQuantity: obs.valueQuantity,
              valueString: obs.valueString,
              referenceRange: obs.referenceRange,
              interpretation: obs.interpretation,
              status: obs.status,
              category: obs.category,
              provenance: obs.provenance,
            );
      final normalized = _normalizer.normalizeObservation(scoped);
      final encodedObs = await _payloadCodec.encodeJson(
        normalized.observation.toJson(),
      );
      if (encodedObs is Failure<Uint8List>) {
        return Failure(encodedObs.error);
      }
      preparedObservations.add((
        _NormalizedRow(normalized),
        (encodedObs as Success<Uint8List>).value,
      ));
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await _db.transaction(() async {
        await _db
            .into(_db.reports)
            .insertOnConflictUpdate(
              ReportsCompanion.insert(
                id: report.id,
                profileId: report.patientId,
                title: report.title,
                reportDate: report.effectiveDateTime.millisecondsSinceEpoch,
                sourceType: report.provenance.sourceType.wireValue,
                sourceName: report.provenance.sourceName,
                attachmentSha256: Value(report.attachmentSha256),
                fhirPayload: reportBlob,
                createdAt: now,
                updatedAt: now,
              ),
            );

        for (final (item, blob) in preparedObservations) {
          await _db
              .into(_db.observationsIndex)
              .insertOnConflictUpdate(item.toCompanion(blob, now));
        }
      });
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save diagnostic report: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> saveStandaloneObservation(
    FhirObservation observation,
  ) async {
    final normalized = _normalizer.normalizeObservation(observation);
    final encoded = await _payloadCodec.encodeJson(
      normalized.observation.toJson(),
    );
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final blob = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      await _db
          .into(_db.observationsIndex)
          .insertOnConflictUpdate(
            _NormalizedRow(normalized).toCompanion(blob, now),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save observation: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<ReportWithObservations?>> getReportWithObservations(
    String reportId,
  ) async {
    try {
      final reportRow = await (_db.select(
        _db.reports,
      )..where((r) => r.id.equals(reportId))).getSingleOrNull();
      if (reportRow == null) return const Success(null);

      final decodedReport = await _payloadCodec.decodeJson(
        reportRow.fhirPayload,
      );
      if (decodedReport is Failure<Map<String, Object?>>) {
        return Failure(decodedReport.error);
      }
      final report = FhirDiagnosticReport.fromJson(
        (decodedReport as Success<Map<String, Object?>>).value,
      );

      final obsRows =
          await (_db.select(_db.observationsIndex)
                ..where((o) => o.reportId.equals(reportId))
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();

      final observations = <IndexedObservation>[];
      for (final row in obsRows) {
        final mapped = await _decodeIndexedObservation(row);
        if (mapped is Failure<IndexedObservation>) return Failure(mapped.error);
        observations.add((mapped as Success<IndexedObservation>).value);
      }

      return Success(
        ReportWithObservations(report: report, observations: observations),
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to load report: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<IndexedObservation>>> getObservationsByCanonicalCode({
    required String profileId,
    required String canonicalCode,
  }) async {
    try {
      final rows =
          await (_db.select(_db.observationsIndex)
                ..where(
                  (o) =>
                      o.profileId.equals(profileId) &
                      o.canonicalCode.equals(canonicalCode),
                )
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();

      final items = <IndexedObservation>[];
      for (final row in rows) {
        final mapped = await _decodeIndexedObservation(row);
        if (mapped is Failure<IndexedObservation>) return Failure(mapped.error);
        items.add((mapped as Success<IndexedObservation>).value);
      }
      return Success(items);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to query observations: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<FhirBundle>> exportProfileBundle(String profileId) async {
    try {
      final patientResult = await getPatient(profileId);
      if (patientResult is Failure<FhirPatient?>) {
        return Failure(patientResult.error);
      }
      final patient = (patientResult as Success<FhirPatient?>).value;
      if (patient == null) {
        return Failure(StorageFailure('Profile not found: $profileId'));
      }

      final entries = <FhirResource>[patient];

      final reportRows =
          await (_db.select(_db.reports)
                ..where((r) => r.profileId.equals(profileId))
                ..orderBy([(r) => OrderingTerm.asc(r.reportDate)]))
              .get();
      for (final row in reportRows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        entries.add(
          FhirDiagnosticReport.fromJson(
            (decoded as Success<Map<String, Object?>>).value,
          ),
        );
      }

      final obsRows =
          await (_db.select(_db.observationsIndex)
                ..where((o) => o.profileId.equals(profileId))
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();
      for (final row in obsRows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        entries.add(
          FhirObservation.fromJson(
            (decoded as Success<Map<String, Object?>>).value,
          ),
        );
      }

      return Success(
        FhirBundle(
          id: 'bundle-$profileId-${DateTime.now().millisecondsSinceEpoch}',
          timestamp: DateTime.now().toUtc(),
          entries: entries,
        ),
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to export FHIR bundle: $error', cause: error),
      );
    }
  }

  Future<Result<IndexedObservation>> _decodeIndexedObservation(
    ObservationsIndexData row,
  ) async {
    final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
    if (decoded is Failure<Map<String, Object?>>) {
      return Failure(decoded.error);
    }
    final observation = FhirObservation.fromJson(
      (decoded as Success<Map<String, Object?>>).value,
    );
    return Success(
      IndexedObservation(
        observation: observation,
        canonicalCode: row.canonicalCode,
        canonicalDisplayName: row.displayName,
        normalizedValue: row.valueNumeric,
        normalizedUnit: row.unit,
        normalizedRefLow: row.refLow,
        normalizedRefHigh: row.refHigh,
        interpretation: row.interpretation != null
            ? ObservationInterpretation.fromCode(row.interpretation!)
            : null,
      ),
    );
  }
}

class _NormalizedRow {
  const _NormalizedRow(this.normalized);

  final NormalizedObservation normalized;

  ObservationsIndexCompanion toCompanion(Uint8List blob, int createdAt) {
    final obs = normalized.observation;
    return ObservationsIndexCompanion.insert(
      id: obs.id,
      profileId: obs.patientId,
      reportId: Value(obs.reportId),
      canonicalCode: normalized.canonicalCode,
      displayName: normalized.canonicalDisplayName,
      valueNumeric: Value(normalized.normalizedValue),
      valueText: Value(obs.valueString),
      unit: Value(normalized.normalizedUnit),
      refLow: Value(normalized.normalizedRefLow),
      refHigh: Value(normalized.normalizedRefHigh),
      interpretation: Value(normalized.interpretation?.code),
      effectiveDate: obs.effectiveDateTime.millisecondsSinceEpoch,
      sourceType: obs.provenance.sourceType.wireValue,
      sourceName: obs.provenance.sourceName,
      fhirPayload: blob,
      createdAt: createdAt,
    );
  }
}
