import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Replaces the `dart:developer` output; tests use it to observe events.
void Function(String event, Map<String, Object?> fields)? localLlmLogSink;

/// Receives the console line of every log event; defaults to [debugPrint].
void Function(String line)? consoleLogSink;

/// Whether log events also go to the console. `dart:developer` output never
/// reaches logcat in release or profile builds, so only debug builds skip it.
bool logToConsole = !kDebugMode;

/// Writes one `vitarca.*` log event to `dart:developer` and, outside debug
/// builds, to the console so `adb logcat | grep <name>` finds it.
void writeVitarcaLog(String name, String event, Map<String, Object?> fields) {
  final details = fields.entries.map((e) => '${e.key}=${e.value}').join(' ');
  final message = details.isEmpty ? event : '$event $details';
  developer.log(message, name: name);
  if (logToConsole) (consoleLogSink ?? debugPrint)('$name: $message');
}

/// Logs a local LLM lifecycle event. Fields carry ids, counts, durations and
/// reasons only; callers must never pass prompt, schema or output text.
void logLocalLlm(String event, Map<String, Object?> fields) {
  final sink = localLlmLogSink;
  if (sink != null) {
    sink(event, fields);
    return;
  }
  writeVitarcaLog('vitarca.local_llm', event, fields);
}
