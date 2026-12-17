import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:vitarca/features/parsing/domain/local_llm_extractor.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';

const _channelName = 'tech.softwareologists.vitarca/local_llm';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final spec = LocalModelCatalog.builtIn.first;
  late Directory dir;
  late String modelPath;
  late List<({String method, Object? args, DateTime start, DateTime end})>
  calls;
  late Future<Object?> Function(MethodCall call) handler;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('llm_runtime_test');
    modelPath = '${dir.path}/model.gguf';
    File(modelPath).writeAsBytesSync([1, 2, 3]);
    calls = [];
    handler = (call) async {
      switch (call.method) {
        case 'isSupported':
          return true;
        case 'generateJson':
        case 'generateText':
          return '{"ok":true}';
        default:
          return null;
      }
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), (
          call,
        ) async {
          final start = DateTime.now();
          try {
            return await handler(call);
          } finally {
            calls.add((
              method: call.method,
              args: call.arguments,
              start: start,
              end: DateTime.now(),
            ));
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), null);
    dir.deleteSync(recursive: true);
  });

  Future<MethodChannelLocalLlmRuntime> ready({
    Duration idle = const Duration(minutes: 5),
  }) async {
    final runtime = MethodChannelLocalLlmRuntime(idleTimeout: idle);
    await runtime.setActiveModel(spec, modelPath);
    return runtime;
  }

  Future<Result<String>> json(MethodChannelLocalLlmRuntime r) =>
      r.generateStructuredJson(
        systemPrompt: 's',
        userPrompt: 'u',
        jsonSchema: '{}',
      );

  test('loads lazily on the first generate call', () async {
    final runtime = await ready();
    expect(calls.where((c) => c.method == 'loadModel'), isEmpty);
    await json(runtime);
    final loads = calls.where((c) => c.method == 'loadModel').toList();
    expect(loads, hasLength(1));
    expect((loads.single.args as Map)['contextTokens'], 4096);
    runtime.dispose();
  });

  test('unloads after the idle timeout', () async {
    final runtime = await ready(idle: const Duration(milliseconds: 50));
    await json(runtime);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final unload = calls.singleWhere((c) => c.method == 'unloadModel');
    expect((unload.args as Map)['reason'], 'idle');
  });

  test('background unload waits for an in-flight generation', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return '{"ok":true}';
      }
      return call.method == 'isSupported' ? true : null;
    };
    final pending = json(runtime);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final unloaded = runtime.unload(LlmUnloadReason.background);
    final result = await pending;
    await unloaded;
    expect(result, isA<Success<String>>());
    final gen = calls.firstWhere((c) => c.method == 'generateJson');
    final unload = calls.firstWhere((c) => c.method == 'unloadModel');
    expect((unload.args as Map)['reason'], 'background');
    expect(unload.start.isBefore(gen.end), isFalse);
    runtime.dispose();
  });

  test('overlapping generations reach the channel one at a time', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateText') {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return 'text';
      }
      return call.method == 'isSupported' ? true : null;
    };
    await Future.wait([
      runtime.generateText(systemPrompt: 's', userPrompt: 'a'),
      runtime.generateText(systemPrompt: 's', userPrompt: 'b'),
    ]);
    final gens = calls.where((c) => c.method == 'generateText').toList();
    expect(gens, hasLength(2));
    expect(gens[1].start.isBefore(gens[0].end), isFalse);
    runtime.dispose();
  });

  for (final method in ['generateJson', 'generateText']) {
    test('reloads once when native reports NOT_LOADED ($method)', () async {
      final runtime = await ready();
      var failed = false;
      handler = (call) async {
        if (call.method == method && !failed) {
          failed = true;
          throw PlatformException(code: 'NOT_LOADED');
        }
        if (call.method == 'isSupported') return true;
        if (call.method == method) return 'out';
        return null;
      };
      final result = method == 'generateJson'
          ? await json(runtime)
          : await runtime.generateText(systemPrompt: 's', userPrompt: 'u');
      expect(result, isA<Success<String>>());
      expect(calls.where((c) => c.method == 'loadModel'), hasLength(2));
      runtime.dispose();
    });
  }

  test('a missing active model file makes the runtime unavailable', () async {
    final runtime = MethodChannelLocalLlmRuntime();
    await runtime.setActiveModel(spec, '/nonexistent');
    expect(runtime.isAvailable, isFalse);
    expect(runtime.activeModelId, spec.id);
  });

  test(
    'no active model returns a failure without touching the channel',
    () async {
      final runtime = MethodChannelLocalLlmRuntime();
      final result = await json(runtime);
      expect(result, isA<Failure<String>>());
      expect(calls, isEmpty);
    },
  );

  test('a second NOT_LOADED fails instead of looping', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        throw PlatformException(code: 'NOT_LOADED');
      }
      return call.method == 'isSupported' ? true : null;
    };
    final result = await json(runtime);
    expect(result, isA<Failure<String>>());
    expect(calls.where((c) => c.method == 'loadModel'), hasLength(2));
    expect(calls.where((c) => c.method == 'generateJson'), hasLength(2));
    runtime.dispose();
  });

  test('another native error returns a failure without reloading', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        throw PlatformException(code: 'GENERATE_FAILED');
      }
      return call.method == 'isSupported' ? true : null;
    };
    final result = await json(runtime);
    expect(result, isA<Failure<String>>());
    expect(calls.where((c) => c.method == 'loadModel'), hasLength(1));
    runtime.dispose();
  });

  test(
    'switching models unloads the old one before the next generation',
    () async {
      final runtime = await ready();
      await json(runtime);
      final pending = runtime.setActiveModel(null, null);
      final after = json(runtime);
      await pending;
      expect(await after, isA<Failure<String>>());
      final unload = calls.singleWhere((c) => c.method == 'unloadModel');
      expect((unload.args as Map)['reason'], 'switched');
      expect(calls.where((c) => c.method == 'generateJson'), hasLength(1));
      runtime.dispose();
    },
  );

  test('re-activating the loaded model keeps the idle unload armed', () async {
    final runtime = await ready(idle: const Duration(milliseconds: 100));
    await json(runtime);
    await runtime.setActiveModel(spec, modelPath);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(calls.where((c) => c.method == 'unloadModel'), hasLength(1));
    expect(
      (calls.singleWhere((c) => c.method == 'unloadModel').args
          as Map)['reason'],
      'idle',
    );
    runtime.dispose();
  });
}
