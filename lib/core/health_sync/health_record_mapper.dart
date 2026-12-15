import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/health_sync/health_data_type.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';

class HealthRecordMapper {
  const HealthRecordMapper();

  static const String exportSourceApp = 'VitArca';

  /// Deterministic so that re-reading a platform record upserts instead of
  /// inserting a second observation.
  static String observationId({
    required String profileId,
    required HealthPlatform platform,
    required String typeId,
    required String platformRecordId,
  }) {
    final digest = sha256.convert(
      utf8.encode('$profileId|${platform.wireValue}|$typeId|$platformRecordId'),
    );
    return 'hs-${digest.toString().substring(0, 32)}';
  }

  FhirObservation toObservation({
    required String profileId,
    required HealthPlatform platform,
    required HealthDataType type,
    required HealthRecord record,
  }) {
    final sourceApp = record.sourceApp?.trim();
    return FhirObservation(
      id: observationId(
        profileId: profileId,
        platform: platform,
        typeId: type.id,
        platformRecordId: record.platformRecordId,
      ),
      patientId: profileId,
      code: FhirCodeableConcept(
        coding: [
          FhirCoding(
            system: MetricNormalizer.loincSystem,
            code: type.loincCode,
            display: type.metricName,
          ),
        ],
        text: type.metricName,
      ),
      effectiveDateTime: record.time.toUtc(),
      valueQuantity: FhirQuantity(value: record.value, unit: record.unit),
      category: type.category,
      provenance: SourceProvenance(
        sourceType: platform.sourceType,
        sourceName: (sourceApp == null || sourceApp.isEmpty)
            ? platform.displayName
            : sourceApp,
        sourceRecordId: record.platformRecordId,
      ),
    );
  }

  HealthRecord? toExportRecord({
    required HealthDataType type,
    required ObservationSummary summary,
  }) {
    final value = summary.normalizedValue;
    final unit = summary.normalizedUnit;
    if (value == null || unit == null) return null;
    if (UnitNormalizer.canonicalize(unit) !=
        UnitNormalizer.canonicalize(type.unit)) {
      return null;
    }
    return HealthRecord(
      typeId: type.id,
      platformRecordId: summary.id,
      clientRecordId: summary.id,
      time: summary.effectiveDate,
      value: value,
      unit: type.unit,
      sourceApp: exportSourceApp,
    );
  }
}
