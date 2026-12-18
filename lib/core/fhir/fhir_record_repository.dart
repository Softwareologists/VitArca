import 'package:equatable/equatable.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/utils/result.dart';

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
    this.specimen = Specimen.unknown,
    this.sectionPanel,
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
  final Specimen specimen;
  final String? sectionPanel;

  @override
  List<Object?> get props => [
    specimen,
    sectionPanel,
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
    this.specimen = Specimen.unknown,
    this.sectionPanel,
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
  final Specimen specimen;
  final String? sectionPanel;

  @override
  List<Object?> get props => [
    specimen,
    sectionPanel,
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

class ObservationSummary extends Equatable {
  const ObservationSummary({
    required this.id,
    required this.profileId,
    required this.canonicalCode,
    required this.effectiveDate,
    required this.sourceType,
    required this.sourceName,
    this.reportId,
    this.normalizedValue,
    this.normalizedUnit,
  });

  final String id;
  final String profileId;
  final String? reportId;
  final String canonicalCode;
  final DateTime effectiveDate;
  final double? normalizedValue;
  final String? normalizedUnit;
  final RecordSourceType sourceType;
  final String sourceName;

  @override
  List<Object?> get props => [
    id,
    profileId,
    reportId,
    canonicalCode,
    effectiveDate,
    normalizedValue,
    normalizedUnit,
    sourceType,
    sourceName,
  ];
}

/// A report removed by [FhirRecordRepository.deleteReport], with the results
/// and PDF hash it held so callers can clean up what lived outside the row.
class DeletedReport extends Equatable {
  const DeletedReport({
    required this.reportId,
    required this.profileId,
    required this.observations,
    this.attachmentSha256,
  });

  final String reportId;
  final String profileId;
  final List<ObservationSummary> observations;
  final String? attachmentSha256;

  @override
  List<Object?> get props => [
    reportId,
    profileId,
    observations,
    attachmentSha256,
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

  Future<Result<void>> saveStandaloneObservations(
    List<FhirObservation> observations,
  );

  Future<Result<List<ObservationSummary>>> listObservationSummaries({
    required String profileId,
    String? canonicalCode,
    RecordSourceType? sourceType,
    DateTime? from,
    DateTime? to,
  });

  Future<Result<int>> deleteStandaloneObservations({
    required String profileId,
    required Iterable<String> observationIds,
  });

  /// Deletes one report of [profileId] and, through the foreign key cascade,
  /// its results. Fails with [StorageFailure] when the profile has no such
  /// report.
  Future<Result<DeletedReport>> deleteReport({
    required String profileId,
    required String reportId,
  });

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
