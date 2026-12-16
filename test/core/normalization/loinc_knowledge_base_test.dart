import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';
import 'package:vitarca/core/normalization/specimen.dart';

import '../../../tool/loinc/loinc_subset.dart';

class _MissingAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw FlutterError('Unable to load asset: "$key".');
}

void main() {
  LoincKnowledgeBase fixtureKnowledgeBase() => LoincKnowledgeBase.parseTsv(
    buildLoincSubsetTsv(
      File('test/fixtures/loinc/Loinc_sample.csv').readAsStringSync(),
      version: '2.81',
    ),
  );

  test('knowledge base finds creatinine by name for each specimen', () {
    final kb = fixtureKnowledgeBase();

    expect(kb.version, '2.81');
    expect(kb.exactMatches('Creatinine').map((t) => t.code), [
      '2160-0',
      '2161-8',
    ]);
    expect(kb.byCode('2161-8')!.specimen, Specimen.urine);
    expect(kb.byCode('2160-0')!.specimen, Specimen.blood);
    expect(kb.byCode('2160-0')!.valueKind, LoincValueKind.numeric);
    expect(kb.byCode('25428-4')!.valueKind, LoincValueKind.graded);
    expect(kb.exactMatches('Haemoglobin').single.code, '718-7');
  });

  test('missing LOINC asset gives an empty knowledge base', () async {
    final kb = await loadLoincKnowledgeBase(_MissingAssetBundle());

    expect(kb.isEmpty, isTrue);
    expect(kb.exactMatches('Creatinine'), isEmpty);
  });

  testWidgets('the bundled LOINC subset knows common lab tests', (
    tester,
  ) async {
    final kb = (await tester.runAsync(
      () => loadLoincKnowledgeBase(rootBundle),
    ))!;

    expect(kb.version, isNotNull);
    expect(kb.byCode('2160-0')!.specimen, Specimen.blood);
    expect(kb.byCode('5803-2')!.specimen, Specimen.urine);
    expect(
      kb.exactMatches('Haemoglobin').map((t) => t.code),
      contains('718-7'),
    );
  });
}
