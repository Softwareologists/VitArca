import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/specimen.dart';

/// Decides when a test name needs its specimen shown, as in "pH · Urine".
///
/// A non-blood reading gets the tag when its name is also used for another
/// specimen, either in the profile's own readings or in LOINC. Readings with
/// an unknown specimen count as blood.
class SpecimenTagPolicy {
  SpecimenTagPolicy({
    required Iterable<(String, Specimen)> observed,
    this.knowledgeBase,
  }) {
    for (final (name, specimen) in observed) {
      _observed
          .putIfAbsent(normalizeMetricLabel(name), () => <Specimen>{})
          .add(_effective(specimen));
    }
  }

  final LoincKnowledgeBase? knowledgeBase;
  final Map<String, Set<Specimen>> _observed = {};

  String label(String name, Specimen specimen) {
    if (specimen == Specimen.blood || specimen == Specimen.unknown) {
      return name;
    }
    final key = normalizeMetricLabel(name);
    if (' $key '.contains(' ${specimen.wireValue} ')) return name;
    final specimens = <Specimen>{
      ...?_observed[key],
      for (final term
          in knowledgeBase?.exactMatches(name) ?? const <LoincTerm>[])
        _effective(term.specimen),
      specimen,
    };
    return specimens.length >= 2 ? '$name · ${specimen.label}' : name;
  }

  static Specimen _effective(Specimen specimen) =>
      specimen == Specimen.unknown ? Specimen.blood : specimen;
}
