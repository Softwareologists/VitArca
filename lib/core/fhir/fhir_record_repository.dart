import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/utils/result.dart';

class IndexedObservation extends Equatable {
  const IndexedObservation({
    required this.observation,
    required this.canonicalCode,
    required this.canonicalDisplayName,
    this.normalizedValue,
    this.normalizedUnit,
    this.normalizedRefLow,
    this.normalizedRefHigh,
    this.interpretation,
  });

  final FhirObservation observation;
  final String canonicalCode;
  final String canonicalDisplayName;
  final double? normalizedValue;
  final String? normalizedUnit;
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

abstract class FhirRecordRepository {
  Future<Result<void>> savePatient(FhirPatient patient);

  Future<Result<FhirPatient?>> getPatient(String patientId);

  Future<Result<void>> saveDiagnosticReport({
    required FhirDiagnosticReport report,
    required List<FhirObservation> observations,
  });

  Future<Result<void>> saveStandaloneObservation(FhirObservation observation);

  Future<Result<ReportWithObservations?>> getReportWithObservations(
    String reportId,
  );

  Future<Result<List<IndexedObservation>>> getObservationsByCanonicalCode({
    required String profileId,
    required String canonicalCode,
  });

  Future<Result<FhirBundle>> exportProfileBundle(String profileId);
}
