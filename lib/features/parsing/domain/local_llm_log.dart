import 'dart:developer' as developer;

/// Logs a local LLM lifecycle event. Fields carry ids, counts, durations and
/// reasons only; callers must never pass prompt, schema or output text.
void logLocalLlm(String event, Map<String, Object?> fields) {
  final details = fields.entries.map((e) => '${e.key}=${e.value}').join(' ');
  developer.log(
    details.isEmpty ? event : '$event $details',
    name: 'vitarca.local_llm',
  );
}
