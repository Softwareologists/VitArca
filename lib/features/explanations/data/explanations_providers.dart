import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/fhir/fhir_port_providers.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/insights/domain/health_insights_service.dart';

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
