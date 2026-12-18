import 'package:equatable/equatable.dart';
import 'package:vitarca/core/normalization/unit_display.dart';
import 'package:vitarca/features/explanations/domain/facts_document.dart';
import 'package:vitarca/features/insights/domain/home_readings.dart';

enum QuestionKind { labChange, notRetested, homeMetricChange, hba1cDifference }

class VisitQuestion extends Equatable {
  const VisitQuestion({
    required this.id,
    required this.text,
    this.kind,
    this.selected = true,
  });

  final String id;

  /// Null for a question the user wrote.
  final QuestionKind? kind;
  final String text;
  final bool selected;

  @override
  List<Object?> get props => [id, kind, text, selected];
}

const int _retestAfterDays = 90;
final RegExp _plainCapitalised = RegExp(r'^[A-Z][a-z]+$');

/// Lower-cases ordinary capitalised words so "Total Cholesterol" reads
/// mid-sentence, and leaves acronyms such as "LDL" and "HbA1c" alone.
String _inSentence(String name) => name
    .split(' ')
    .map((w) => _plainCapitalised.hasMatch(w) ? w.toLowerCase() : w)
    .join(' ');

String _withUnit(String value, String unit) =>
    humanizeUnits(unit.isEmpty ? value : '$value $unit');

/// The only source of visit questions. Each question states what was
/// observed and asks whether it is a concern, and never names a diagnosis,
/// cause or treatment.
List<VisitQuestion> buildVisitQuestions(
  VisitFacts facts, {
  required DateTime today,
}) {
  final questions = <VisitQuestion>[];

  for (final c in [...facts.changes, ...facts.qualitativeChanges]) {
    final changed = c.previous.status != c.latest.status;
    final unchanged = c.previous.valueText == c.latest.valueText && !changed;
    if (unchanged || (!c.latest.status.isOutOfRange && !changed)) continue;
    final word = switch (c.change.direction) {
      ChangeDirection.down => 'drop',
      ChangeDirection.up => 'rise',
      ChangeDirection.same => 'change',
    };
    questions.add(
      VisitQuestion(
        id: 'labChange:${c.canonicalCode}:${formatFactDate(c.latest.date)}',
        kind: QuestionKind.labChange,
        text:
            'My ${_inSentence(c.test)} went from '
            '${_withUnit(c.previous.valueText, c.previous.unit)} on '
            '${formatFactDate(c.previous.date)} to '
            '${_withUnit(c.latest.valueText, c.latest.unit)} on '
            '${formatFactDate(c.latest.date)}. Is this $word of any concern?',
      ),
    );
  }

  for (final u in facts.unretested) {
    final age = daysBetween(localDay(u.latest.date), localDay(today));
    if (age <= _retestAfterDays) continue;
    final flag = switch (u.latest.status) {
      ResultStatus.low => 'low',
      ResultStatus.high => 'high',
      _ => null,
    };
    if (flag == null) continue;
    questions.add(
      VisitQuestion(
        id: 'notRetested:${u.canonicalCode}',
        kind: QuestionKind.notRetested,
        text:
            'My ${_inSentence(u.test)} was flagged $flag on '
            '${formatFactDate(u.latest.date)} and hasn\'t been retested '
            'since. Is it time to recheck it?',
      ),
    );
  }

  for (final h in facts.homeChanges) {
    questions.add(
      VisitQuestion(
        id: 'homeMetricChange:${h.metricId}',
        kind: QuestionKind.homeMetricChange,
        text:
            'My average ${_inSentence(h.metric)} was '
            '${_withUnit(h.previousAverage, h.unit)} from '
            '${formatFactDate(h.previousStart)} to '
            '${formatFactDate(h.previousEnd)} and '
            '${_withUnit(h.currentAverage, h.unit)} from '
            '${formatFactDate(h.currentStart)} to '
            '${formatFactDate(h.currentEnd)}. Is this change of any concern?',
      ),
    );
  }

  final a1c = facts.hba1c;
  if (a1c != null && a1c.exceedsMargin) {
    questions.add(
      VisitQuestion(
        id: 'hba1cDifference:${formatFactDate(a1c.date)}',
        kind: QuestionKind.hba1cDifference,
        text:
            'My HbA1c of ${a1c.percent}% on ${formatFactDate(a1c.date)} '
            'corresponds to an estimated average glucose of '
            '${a1c.estimatedAverageGlucose} ${a1c.glucoseUnit}, while my '
            'home readings in the 90 days before averaged '
            '${a1c.homeAverageGlucose} ${a1c.glucoseUnit}. '
            'Is this difference of any concern?',
      ),
    );
  }

  return questions;
}
