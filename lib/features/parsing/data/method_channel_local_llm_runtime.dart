import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/local_llm_extractor.dart';

class MethodChannelLocalLlmRuntime implements LocalLlmRuntime {
  MethodChannelLocalLlmRuntime({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/local_llm');

  final MethodChannel _channel;
  bool _loaded = false;

  @override
  bool get isModelLoaded => _loaded;

  Future<Result<void>> loadModel(String modelPath) async {
    try {
      await _channel.invokeMethod<void>('loadModel', {'path': modelPath});
      _loaded = true;
      return const Success(null);
    } on MissingPluginException catch (error) {
      _loaded = false;
      return Failure(
        PlatformFailure('Local LLM runtime channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      _loaded = false;
      return Failure(
        PlatformFailure(
          'Failed to load local LLM: ${error.message}',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    if (!_loaded) {
      return const Failure(
        PlatformFailure('No local LLM model is currently loaded.'),
      );
    }
    try {
      final response = await _channel.invokeMethod<String>('generateJson', {
        'systemPrompt': systemPrompt,
        'userPrompt': userPrompt,
        'jsonSchema': jsonSchema,
      });
      if (response == null || response.trim().isEmpty) {
        return const Failure(
          ParsingFailure('Local LLM returned an empty response.'),
        );
      }
      return Success(response);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Local LLM runtime channel unavailable.', cause: error),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Local LLM inference failed: ${error.message}',
          cause: error,
        ),
      );
    }
  }
}
