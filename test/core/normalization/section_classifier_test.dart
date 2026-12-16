import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/normalization/section_classifier.dart';
import 'package:vitarca/core/normalization/specimen.dart';

void main() {
  const classifier = SectionClassifier();

  test('classifies printed section headings from several lab styles', () {
    for (final heading in [
      'URINE ROUTINE',
      'Urine Examination',
      'CUE',
      'Complete Urine Examination (CUE)',
    ]) {
      final info = classifier.classify(heading);
      expect(info?.specimen, Specimen.urine, reason: heading);
      expect(info?.panelName, 'Urine Analysis', reason: heading);
    }
    expect(classifier.classify('STOOL EXAMINATION')?.specimen, Specimen.stool);
    expect(classifier.classify('SEROLOGY')?.panelName, 'Serology');
    expect(classifier.classify('SEROLOGY')?.specimen, Specimen.blood);
    expect(classifier.classify('LIPID PROFILE')?.panelName, 'Lipid Profile');
    expect(classifier.classify('Patient Name'), isNull);
    expect(classifier.looksLikeHeading('URINE EXAMINATION'), isTrue);
    expect(classifier.looksLikeHeading('Urine Glucose 120 mg/dL'), isFalse);
  });

  test('takes only heading lines as section headings', () {
    for (final heading in [
      'URINE ROUTINE & MICROSCOPY',
      'Complete Urine Examination (CUE)',
      'STOOL ROUTINE EXAMINATION',
      'Kidney Function Test',
      'Complete Blood Count (CBC)',
    ]) {
      expect(classifier.looksLikeHeading(heading), isTrue, reason: heading);
    }
    for (final line in [
      'Urine Glucose | Absent',
      'Urine Culture: No growth',
      'Kindly correlate with urine findings',
      'Urine Ketones Negative',
    ]) {
      expect(classifier.looksLikeHeading(line), isFalse, reason: line);
    }
  });
}
