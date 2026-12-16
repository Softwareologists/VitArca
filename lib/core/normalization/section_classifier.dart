import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/specimen.dart';

/// What a printed report section says about the rows under it.
class SectionInfo {
  const SectionInfo(this.specimen, this.panelName);

  final Specimen specimen;
  final String? panelName;
}

/// Maps printed section headings such as "URINE ROUTINE" or "CUE" to a
/// specimen and an app panel.
class SectionClassifier {
  const SectionClassifier();

  static const _rules = <(List<String>, SectionInfo)>[
    (
      ['urine', 'urinalysis', 'cue'],
      SectionInfo(Specimen.urine, 'Urine Analysis'),
    ),
    (
      ['stool', 'motion', 'faeces', 'feces'],
      SectionInfo(Specimen.stool, 'Stool Examination'),
    ),
    (['serology', 'serological'], SectionInfo(Specimen.blood, 'Serology')),
    (
      ['complete blood count', 'cbc', 'hemogram', 'haemogram'],
      SectionInfo(Specimen.blood, 'Complete Blood Count'),
    ),
    (['lipid'], SectionInfo(Specimen.blood, 'Lipid Profile')),
    (['liver function', 'lft'], SectionInfo(Specimen.blood, 'Liver Function')),
    (
      ['kidney function', 'renal function', 'kft', 'rft'],
      SectionInfo(Specimen.blood, 'Kidney Function'),
    ),
    (['thyroid'], SectionInfo(Specimen.blood, 'Thyroid Panel')),
    (
      ['haematology', 'hematology', 'biochemistry'],
      SectionInfo(Specimen.blood, null),
    ),
  ];

  SectionInfo? classify(String? heading) {
    if (heading == null) return null;
    final padded = ' ${normalizeMetricLabel(heading)} ';
    if (padded.trim().isEmpty) return null;
    for (final (phrases, info) in _rules) {
      if (phrases.any((phrase) => padded.contains(' $phrase '))) return info;
    }
    return null;
  }

  static const _headingWords = {
    'examination',
    'exam',
    'routine',
    'analysis',
    'profile',
    'report',
    'test',
    'tests',
    'panel',
    'function',
    'functions',
    'microscopy',
    'microscopic',
    'physical',
    'chemical',
    'complete',
    'full',
    'and',
    'with',
    'of',
    'the',
    'for',
    're',
    'r',
    'e',
    'count',
    'blood',
    'investigation',
    'investigations',
    'immunology',
    'section',
    'department',
    'screening',
  };

  static final Set<String> _phraseWords = {
    for (final (phrases, _) in _rules)
      for (final phrase in phrases) ...phrase.split(' '),
  };

  /// Whether a report line reads as a section heading rather than a result
  /// row or a sentence: a single cell with no digits, made only of section
  /// names and heading words such as "Examination" or "Routine".
  bool looksLikeHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || RegExp(r'[\d|:\t]|\s{2,}').hasMatch(trimmed)) {
      return false;
    }
    final words = normalizeMetricLabel(trimmed).split(' ');
    if (words.length > 6) return false;
    if (words.any(
      (w) => !_headingWords.contains(w) && !_phraseWords.contains(w),
    )) {
      return false;
    }
    return classify(trimmed) != null;
  }
}
