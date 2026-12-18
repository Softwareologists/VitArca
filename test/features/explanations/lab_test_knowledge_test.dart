import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/features/explanations/data/asset_lab_test_knowledge_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ferritin resolves to its MedlinePlus entry', () async {
    final repository = await AssetLabTestKnowledgeRepository.load(rootBundle);
    final entry = await repository.forLoinc('2276-4');

    expect(entry?.title, contains('Ferritin'));
    expect(entry?.whatIsIt, isNotNull);
  });

  test('an unknown code returns null', () async {
    final repository = await AssetLabTestKnowledgeRepository.load(rootBundle);

    expect(await repository.forLoinc('0000-0'), isNull);
  });
}
