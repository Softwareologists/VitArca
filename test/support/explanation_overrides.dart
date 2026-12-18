import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/health_sync/health_platform.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/health_sync/health_record_mapper.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:vitarca/features/explanations/domain/facts_document.dart';
import 'package:vitarca/features/explanations/presentation/explanations_controller.dart';
import 'package:vitarca/features/insights/presentation/insights_controller.dart';

/// Wires the explanation ports over the real MedlinePlus asset and the given
/// record repository.
List<Override> explanationOverrides({
  required FhirRecordRepository recordRepository,
}) => [
  labTestKnowledgePortProvider.overrideWith(
    (ref) => AssetLabTestKnowledgeRepository.load(rootBundle),
  ),
  factsDocumentBuilderPortProvider.overrideWith((ref) async {
    return FactsDocumentBuilder(
      recordRepository: recordRepository,
      insights: ref.watch(healthInsightsServicePortProvider),
      knowledge: await ref.watch(labTestKnowledgePortProvider.future),
      formatter: ref.watch(metricDisplayFormatterProvider),
      preferences: ref.watch(effectiveUnitPreferencesProvider),
    );
  }),
];

int _seq = 0;

Future<void> saveHomeReading(
  FhirRecordRepository repository,
  String profileId,
  String typeId,
  DateTime time,
  double value,
) {
  final type = HealthDataTypeRegistry.standardTypes.firstWhere(
    (t) => t.id == typeId,
  );
  return repository.saveStandaloneObservation(
    const HealthRecordMapper().toObservation(
      profileId: profileId,
      platform: HealthPlatform.healthConnect,
      type: type,
      record: HealthRecord(
        typeId: typeId,
        platformRecordId: 'home-${_seq++}',
        time: time,
        value: value,
        unit: type.unit,
      ),
    ),
  );
}
