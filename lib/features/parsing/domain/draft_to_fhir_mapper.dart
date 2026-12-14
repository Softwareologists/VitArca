import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';

class DraftToFhirMapper {
  const DraftToFhirMapper(this._normalizer);

  final MetricNormalizer _normalizer;

  ({FhirDiagnosticReport report, List<FhirObservation> observations}) map({
    required ParsedReportDraft draft,
    required String patientId,
    required String reportId,
    String? attachmentSha256,
    DateTime? fallbackDate,
  }) {
    final effectiveDate = (draft.reportDate ?? fallbackDate ?? DateTime.now())
        .toUtc();
    final provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: draft.vendorName,
    );

    final observations = <FhirObservation>[];
    final observationIds = <String>[];

    for (var i = 0; i < draft.observations.length; i++) {
      final item = draft.observations[i];
      final obsId = '$reportId-obs-${i + 1}';
      observationIds.add(obsId);

      final resolved = _normalizer.resolveMetric(
        item.canonicalCode ?? item.rawLabel,
      );
      final loincCode = item.canonicalCode ?? resolved?.loincCode;
      final displayName =
          item.canonicalName ?? resolved?.canonicalName ?? item.rawLabel;

      final coding = <FhirCoding>[
        if (loincCode != null && !loincCode.startsWith('custom:'))
          FhirCoding(
            system: MetricNormalizer.loincSystem,
            code: loincCode,
            display: displayName,
          ),
      ];

      final unit = item.unit ?? resolved?.canonicalUnit ?? '';
      final quantity = item.numericValue != null
          ? FhirQuantity(value: item.numericValue!, unit: unit)
          : null;

      final ranges = <FhirReferenceRange>[
        if (item.refLow != null ||
            item.refHigh != null ||
            item.rawReferenceText != null)
          FhirReferenceRange(
            low: item.refLow != null
                ? FhirQuantity(value: item.refLow!, unit: unit)
                : null,
            high: item.refHigh != null
                ? FhirQuantity(value: item.refHigh!, unit: unit)
                : null,
            text: item.rawReferenceText,
          ),
      ];

      final interpretation = item.numericValue != null
          ? _normalizer.evaluateInterpretation(
              value: item.numericValue!,
              refLow: item.refLow,
              refHigh: item.refHigh,
            )
          : null;

      observations.add(
        FhirObservation(
          id: obsId,
          patientId: patientId,
          reportId: reportId,
          code: FhirCodeableConcept(coding: coding, text: item.rawLabel),
          effectiveDateTime: effectiveDate,
          valueQuantity: quantity,
          valueString: item.textValue,
          referenceRange: ranges,
          interpretation: interpretation == ObservationInterpretation.unknown
              ? null
              : interpretation,
          provenance: provenance,
        ),
      );
    }

    final report = FhirDiagnosticReport(
      id: reportId,
      patientId: patientId,
      title: draft.reportTitle,
      effectiveDateTime: effectiveDate,
      observationIds: observationIds,
      attachmentSha256: attachmentSha256,
      provenance: provenance,
    );

    return (report: report, observations: observations);
  }
}
