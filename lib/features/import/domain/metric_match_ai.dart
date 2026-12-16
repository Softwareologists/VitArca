import 'dart:async';
import 'dart:convert';

import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/core/normalization/specimen.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/llm_page_extraction_runner.dart';

/// One printed test name for the AI tier to match.
class AiMatchQuery {
  const AiMatchQuery({
    required this.rowId,
    required this.label,
    required this.specimen,
    required this.candidates,
    this.unit,
  });

  final String rowId;
  final String label;
  final Specimen specimen;
  final String? unit;
  final List<MatchCandidate> candidates;
}

/// Asks a language model which candidate metric each printed test name
/// belongs to, in one call per import.
///
/// The prompt carries only names, specimens, units and candidate codes,
/// never values, dates or patient details. A model that fails, answers late
/// or names a code outside a row's candidates yields no suggestion.
class MetricMatchAiAdvisor {
  const MetricMatchAiAdvisor({
    required this.generator,
    this.timeout = const Duration(seconds: 45),
  });

  /// The model to use now, or null when none is configured or loaded.
  final Future<LlmStructuredJsonGenerator?> Function() generator;
  final Duration timeout;

  static const String systemPrompt =
      'You match laboratory test names printed on lab reports to standard '
      'tests. For each row, pick the candidate code that names the same test '
      'measured in the same specimen, or null when no candidate does. '
      'Answer only with JSON.';

  static const String jsonSchema = '''
{
  "type": "object",
  "additionalProperties": false,
  "required": ["matches"],
  "properties": {
    "matches": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["id", "code"],
        "properties": {
          "id": { "type": "string" },
          "code": { "type": ["string", "null"] }
        }
      }
    }
  }
}
''';

  Future<bool> isAvailable() async {
    try {
      return await generator() != null;
    } on Object {
      return false;
    }
  }

  /// The user prompt for [queries]; rows are numbered, not named by id.
  static String buildUserPrompt(List<AiMatchQuery> queries) => jsonEncode({
    'rows': [
      for (var i = 0; i < queries.length; i++)
        {
          'id': 'r${i + 1}',
          'label': queries[i].label,
          'specimen': queries[i].specimen.label,
          if (queries[i].unit != null && queries[i].unit!.trim().isNotEmpty)
            'unit': queries[i].unit,
          'candidates': [
            for (final c in queries[i].candidates)
              {'code': c.code, 'name': c.name},
          ],
        },
    ],
  });

  /// The suggested candidate per row id; rows without one are left out.
  Future<Map<String, MatchCandidate>> suggest(
    List<AiMatchQuery> queries,
  ) async {
    final asked = [
      for (final q in queries)
        if (q.candidates.isNotEmpty) q,
    ];
    if (asked.isEmpty) return const {};
    try {
      final generate = await generator();
      if (generate == null) return const {};
      final reply = await generate(
        systemPrompt: systemPrompt,
        userPrompt: buildUserPrompt(asked),
        jsonSchema: jsonSchema,
      ).timeout(timeout);
      if (reply is! Success<String>) return const {};
      return _parse(reply.value, asked);
    } on Object {
      return const {};
    }
  }

  static Map<String, MatchCandidate> _parse(
    String raw,
    List<AiMatchQuery> asked,
  ) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return const {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw.substring(start, end + 1));
    } on FormatException {
      return const {};
    }
    if (decoded is! Map<String, Object?>) return const {};
    final matches = decoded['matches'];
    if (matches is! List) return const {};
    final result = <String, MatchCandidate>{};
    for (final match in matches.whereType<Map<String, Object?>>()) {
      final id = match['id'];
      final code = match['code'];
      if (id is! String || code is! String || !id.startsWith('r')) continue;
      final index = int.tryParse(id.substring(1));
      if (index == null || index < 1 || index > asked.length) continue;
      final query = asked[index - 1];
      for (final candidate in query.candidates) {
        if (candidate.code == code) {
          result[query.rowId] = MatchCandidate(
            code: candidate.code,
            name: candidate.name,
            panelName: candidate.panelName,
            tier: MatchTier.ai,
          );
          break;
        }
      }
    }
    return result;
  }
}
