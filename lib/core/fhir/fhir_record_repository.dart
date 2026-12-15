import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';

class IndexedObservation extends Equatable {
  const IndexedObservation({
    required this.observation,
    required this.canonicalCode,
    required this.canonicalDisplayName,
    this.normalizedValue,
    this.normalizedUnit,
    this.originalValue,
    this.originalUnit,
    this.normalizationStatus = ValueNormalizationStatus.normalized,
    this.normalizedRefLow,
    this.normalizedRefHigh,
    this.interpretation,
  });

  final FhirObservation observation;
  final String canonicalCode;
  final String canonicalDisplayName;
  final double? normalizedValue;
  final String? normalizedUnit;
  final double? originalValue;
  final String? originalUnit;
  final ValueNormalizationStatus normalizationStatus;
  final double? normalizedRefLow;
  final double? normalizedRefHigh;
  final ObservationInterpretation? interpretation;

  @override
  List<Object?> get props => [
    observation,
    canonicalCode,
    canonicalDisplayName,
    normalizedValue,
    normalizedUnit,
    originalValue,
    originalUnit,
    normalizationStatus,
    normalizedRefLow,
    normalizedRefHigh,
    interpretation,
  ];
}

class ReportWithObservations extends Equatable {
  const ReportWithObservations({
    required this.report,
    required this.observations,
  });

  final FhirDiagnosticReport report;
  final List<IndexedObservation> observations;

  @override
  List<Object?> get props => [report, observations];
}

class ProfileMetricOverview extends Equatable {
  const ProfileMetricOverview({
    required this.canonicalCode,
    required this.displayName,
    required this.observationCount,
    required this.latestDate,
    this.latestValue,
    this.latestValueText,
    this.unit,
    this.latestOriginalValue,
    this.latestOriginalUnit,
    this.latestNormalizationStatus = ValueNormalizationStatus.normalized,
    this.interpretation,
  });

  final String canonicalCode;
  final String displayName;
  final double? latestValue;
  final String? latestValueText;
  final String? unit;
  final double? latestOriginalValue;
  final String? latestOriginalUnit;
  final ValueNormalizationStatus latestNormalizationStatus;
  final ObservationInterpretation? interpretation;
  final int observationCount;
  final DateTime latestDate;

  @override
  List<Object?> get props => [
    canonicalCode,
    displayName,
    latestValue,
    latestValueText,
    unit,
    latestOriginalValue,
    latestOriginalUnit,
    latestNormalizationStatus,
    interpretation,
    observationCount,
    latestDate,
  ];
}

abstract class FhirRecordRepository {
  Future<Result<void>> savePatient(FhirPatient patient);

  Future<Result<FhirPatient?>> getPatient(String patientId);

  Future<Result<void>> saveDiagnosticReport({
    required FhirDiagnosticReport report,
    required List<FhirObservation> observations,
  });

  Future<Result<void>> saveStandaloneObservation(FhirObservation observation);

  Future<Result<List<FhirDiagnosticReport>>> listReportsForProfile(
    String profileId,
  );

  Future<Result<List<IndexedObservation>>> listObservationsForProfile(
    String profileId,
  );

  Future<Result<List<ProfileMetricOverview>>> listMetricSeriesOverviews(
    String profileId,
  );

  Future<Result<ReportWithObservations?>> getReportWithObservations(
    String reportId, {
    String? profileId,
  });

  Future<Result<List<IndexedObservation>>> getObservationsByCanonicalCode({
    required String profileId,
    required String canonicalCode,
  });

  Future<Result<FhirBundle>> exportProfileBundle(String profileId);
}
