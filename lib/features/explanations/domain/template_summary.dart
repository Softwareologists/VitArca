import 'package:phr/core/brand.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';

String _list(List<String> items) {
  if (items.length < 2) return items.join();
  return '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}

/// The summary written without a model, from the same facts.
String templateReportSummary(ReportFacts facts) {
  final count = facts.results.length;
  final out = [
    for (final r in facts.results)
      if (r.current.status.isOutOfRange) r,
  ];
  final sentences = <String>[
    'This report has $count ${count == 1 ? 'result' : 'results'}.',
    if (out.isEmpty)
      'None are outside the range.'
    else
      '${out.length == 1 ? '1 is' : '${out.length} are'} outside the range: '
          '${_list([for (final r in out) '${r.test} (${r.current.status.name})'])}.',
  ];
  for (final r in facts.results) {
    final previous = r.previous;
    if (previous == null || previous.valueText == r.current.valueText) {
      continue;
    }
    sentences.add(
      'Compared with ${formatFactDate(previous.date)}, ${r.test} went from '
      '${previous.valueText} to ${r.current.valueWithUnit}.',
    );
  }
  return sentences.join(' ');
}

const String explanationDisclaimer =
    '${Brand.name} explains your results in plain words. It doesn\'t give medical '
    'advice. Talk to your doctor about what your results mean for you.';
