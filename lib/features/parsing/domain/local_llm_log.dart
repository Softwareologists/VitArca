import 'dart:developer' as developer;

/// Replaces the `dart:developer` output; tests use it to observe events.
void Function(String event, Map<String, Object?> fields)? localLlmLogSink;

/// Logs a local LLM lifecycle event. Fields carry ids, counts, durations and
/// reasons only; callers must never pass prompt, schema or output text.
void logLocalLlm(String event, Map<String, Object?> fields) {
  final sink = localLlmLogSink;
  if (sink != null) {
    sink(event, fields);
    return;
  }
  final details = fields.entries.map((e) => '${e.key}=${e.value}').join(' ');
  developer.log(
    details.isEmpty ? event : '$event $details',
    name: 'vitarca.local_llm',
  );
}
