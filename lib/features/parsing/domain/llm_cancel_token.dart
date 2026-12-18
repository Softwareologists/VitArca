import 'dart:async';

/// Lets a caller stop on-device generations started inside [run]. The runtime
/// finds the token through the zone, so the extraction code in between
/// needs no extra parameter.
class LlmCancelToken {
  static const Symbol _zoneKey = #vitarcaLlmCancelToken;

  final List<void Function()> _listeners = [];
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// The token of the zone the caller runs in, if any.
  static LlmCancelToken? get current =>
      Zone.current[_zoneKey] as LlmCancelToken?;

  Future<T> run<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_zoneKey: this});

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Returns a function that removes the listener.
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
