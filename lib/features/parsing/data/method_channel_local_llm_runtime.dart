import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/local_llm_extractor.dart';
import 'package:vitarca/features/parsing/domain/local_llm_log.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';

/// Drives the native llama.cpp runtime. Loads the active model lazily, runs
/// one native call at a time, and unloads after an idle timeout or when asked.
/// Native code can unload on its own under memory pressure, so a NOT_LOADED
/// reply triggers one reload and retry.
class MethodChannelLocalLlmRuntime
    implements LocalLlmRuntime, LocalLlmReadiness {
  MethodChannelLocalLlmRuntime({
    MethodChannel? channel,
    this.idleTimeout = const Duration(minutes: 5),
    this.threads = 4,
  }) : _channel =
           channel ??
           const MethodChannel('tech.softwareologists.vitarca/local_llm');

  static const _contextTokens = 4096;
  static const _jsonMaxTokens = 2048;

  final MethodChannel _channel;
  final Duration idleTimeout;
  int threads;

  LocalModelSpec? _spec;
  String? _path;
  bool _loaded = false;
  bool? _supported;
  Timer? _idleTimer;
  bool _disposed = false;
  Future<void> _queue = Future<void>.value();

  /// Completes when the startup restore of the active model has finished.
  @override
  Future<void> ready = Future<void>.value();

  String? get activeModelId => _spec?.id;

  @override
  bool get isAvailable {
    final path = _path;
    return _spec != null && path != null && File(path).existsSync();
  }

  Future<bool> isSupported() async {
    final cached = _supported;
    if (cached != null) return cached;
    try {
      _supported = await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      _supported = false;
    } on PlatformException {
      _supported = false;
    }
    return _supported!;
  }

  Future<void> setActiveModel(LocalModelSpec? spec, String? path) {
    return _enqueue(() async {
      if (_spec?.id != spec?.id || _path != path) {
        _idleTimer?.cancel();
        await _unloadNow(LlmUnloadReason.switched);
      }
      _spec = spec;
      _path = path;
    });
  }

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) {
    return _generate('generateJson', {
      'systemPrompt': systemPrompt,
      'userPrompt': userPrompt,
      'jsonSchema': jsonSchema,
      'maxTokens': _jsonMaxTokens,
    }, grammar: true);
  }

  @override
  Future<Result<String>> generateText({
    required String systemPrompt,
    required String userPrompt,
    int maxTokens = 512,
  }) {
    return _generate('generateText', {
      'systemPrompt': systemPrompt,
      'userPrompt': userPrompt,
      'maxTokens': maxTokens,
    }, grammar: false);
  }

  @override
  Future<void> unload(LlmUnloadReason reason) {
    _idleTimer?.cancel();
    return _enqueue(() => _unloadNow(reason));
  }

  Future<void> _unloadNow(LlmUnloadReason reason) async {
    if (!_loaded) return;
    _loaded = false;
    try {
      await _channel.invokeMethod<void>('unloadModel', {'reason': reason.name});
    } on MissingPluginException {
      // Nothing native to unload.
    } on PlatformException {
      // Native already dropped the model.
    }
    logLocalLlm('unload', {'model': _spec?.id, 'reason': reason.name});
  }

  void dispose() {
    _disposed = true;
    _idleTimer?.cancel();
  }

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final result = _queue.then((_) => task());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<Result<String>> _generate(
    String method,
    Map<String, Object?> args, {
    required bool grammar,
  }) {
    _idleTimer?.cancel();
    return _enqueue(() async {
      final spec = _spec;
      if (!isAvailable || spec == null) {
        return const Failure(
          PlatformFailure('No local LLM model is currently active.'),
        );
      }
      final stopwatch = Stopwatch()..start();
      try {
        final loadFailure = await _ensureLoaded(spec);
        if (loadFailure != null) return Failure(loadFailure);
        final callArgs = {...args, 'temperature': spec.recommendedTemperature};
        String? response;
        try {
          response = await _channel.invokeMethod<String>(method, callArgs);
        } on PlatformException catch (error) {
          if (error.code != 'NOT_LOADED') rethrow;
          _loaded = false;
          final reloadFailure = await _ensureLoaded(spec);
          if (reloadFailure != null) return Failure(reloadFailure);
          response = await _channel.invokeMethod<String>(method, callArgs);
        }
        if (response == null || response.trim().isEmpty) {
          return const Failure(
            ParsingFailure('Local LLM returned an empty response.'),
          );
        }
        logLocalLlm('generation', {
          'model': spec.id,
          'method': method,
          'outputChars': response.length,
          'durationMs': stopwatch.elapsedMilliseconds,
          'grammar': grammar,
        });
        return Success(response);
      } on MissingPluginException catch (error) {
        return Failure(
          PlatformFailure(
            'Local LLM runtime channel unavailable.',
            cause: error,
          ),
        );
      } on PlatformException catch (error) {
        logLocalLlm('generation_failed', {
          'model': spec.id,
          'code': error.code,
          'durationMs': stopwatch.elapsedMilliseconds,
        });
        return Failure(
          PlatformFailure(
            'Local LLM inference failed: ${error.message}',
            cause: error,
          ),
        );
      } finally {
        _scheduleIdleUnload();
      }
    });
  }

  Future<PlatformFailure?> _ensureLoaded(LocalModelSpec spec) async {
    if (_loaded) return null;
    if (!await isSupported()) {
      logLocalLlm('extractor_skipped', {
        'id': 'local_llm',
        'reason': 'unsupported_device',
      });
      return const PlatformFailure(
        'On-device AI is not supported on this device.',
      );
    }
    final path = _path!;
    final stopwatch = Stopwatch()..start();
    try {
      await _channel.invokeMethod<void>('loadModel', {
        'path': path,
        'contextTokens': _contextTokens,
        'threads': threads,
      });
      _loaded = true;
      logLocalLlm('model_load', {
        'model': spec.id,
        'bytes': File(path).lengthSync(),
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      return null;
    } on MissingPluginException catch (error) {
      return PlatformFailure(
        'Local LLM runtime channel unavailable.',
        cause: error,
      );
    } on PlatformException catch (error) {
      logLocalLlm('extractor_skipped', {
        'id': 'local_llm',
        'reason': 'load_failed',
      });
      logLocalLlm('model_load_failed', {
        'model': spec.id,
        'code': error.code,
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      return PlatformFailure(
        'Failed to load local LLM: ${error.message}',
        cause: error,
      );
    }
  }

  void _scheduleIdleUnload() {
    _idleTimer?.cancel();
    if (_disposed) return;
    _idleTimer = Timer(idleTimeout, () => unload(LlmUnloadReason.idle));
  }
}
