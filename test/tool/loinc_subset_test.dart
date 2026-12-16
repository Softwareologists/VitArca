import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/normalization/specimen.dart';

import '../../tool/loinc/loinc_subset.dart';

void main() {
  test('loinc subset keeps active ranked laboratory rows only', () {
    final csv = File('test/fixtures/loinc/Loinc_sample.csv').readAsStringSync();

    final lines = buildLoincSubsetTsv(
      csv,
      version: '2.81',
    ).trimRight().split('\n');

    expect(lines.first, '#LOINC\t2.81');
    expect(lines[1].split('\t'), loincSubsetColumns);
    final rows = {
      for (final line in lines.skip(2))
        line.split('\t').first: line.split('\t'),
    };
    expect(
      rows.keys,
      unorderedEquals(['2160-0', '2161-8', '718-7', '25428-4']),
    );
    final shortName = loincSubsetColumns.indexOf('SHORTNAME');
    expect(rows['2160-0']![shortName], 'Creat SerPl-mCnc');
    expect(rows['2160-0']!.length, loincSubsetColumns.length);
  });

  test('specimen from LOINC system', () {
    for (final system in ['Ser/Plas', 'Bld', 'BldV', 'Ser']) {
      expect(Specimen.fromLoincSystem(system), Specimen.blood, reason: system);
    }
    expect(Specimen.fromLoincSystem('Urine'), Specimen.urine);
    expect(Specimen.fromLoincSystem('Urine sed'), Specimen.urine);
    expect(Specimen.fromLoincSystem('Stool'), Specimen.stool);
    expect(Specimen.fromLoincSystem('CSF'), Specimen.other);
  });
}
