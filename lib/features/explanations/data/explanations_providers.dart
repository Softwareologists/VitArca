import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_port_providers.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:vitarca/features/explanations/domain/facts_document.dart';
import 'package:vitarca/features/explanations/domain/lab_test_knowledge.dart';
import 'package:vitarca/features/insights/domain/health_insights_service.dart';

final labTestKnowledgeRepositoryProvider =
    FutureProvider<LabTestKnowledgeRepository>((ref) {
      final AssetBundle bundle = ref.watch(loincAssetBundleProvider);
      return AssetLabTestKnowledgeRepository.load(bundle);
    });

final factsDocumentBuilderProvider = FutureProvider<FactsDocumentBuilder>((
  ref,
) async {
  final knowledge = await ref.watch(labTestKnowledgeRepositoryProvider.future);
  final recordRepository = ref.watch(fhirRecordRepositoryPortProvider);
  final formatter = ref.watch(metricDisplayFormatterProvider);
  final preferences = ref.watch(effectiveUnitPreferencesProvider);
  return FactsDocumentBuilder(
    recordRepository: recordRepository,
    insights: HealthInsightsService(
      recordRepository: recordRepository,
      formatter: formatter,
      preferences: preferences,
    ),
    knowledge: knowledge,
    formatter: formatter,
    preferences: preferences,
  );
});
