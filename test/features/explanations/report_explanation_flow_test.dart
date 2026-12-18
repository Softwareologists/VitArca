import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/features/explanations/domain/template_summary.dart';
import 'package:vitarca/features/explanations/presentation/explanations_controller.dart';
import 'package:vitarca/features/explanations/presentation/report_explanation_section.dart';
import 'package:vitarca/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:vitarca/features/parsing/data/parsing_providers.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';

import 'explanations_fixture.dart';

const _channelName = 'tech.softwareologists.vitarca/local_llm';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ExplanationsFixture fx;
  late Directory dir;
  late List<String> nativeCalls;

  setUp(() async {
    fx = await ExplanationsFixture.create();
    dir = Directory.systemTemp.createTempSync('explain_model');
    nativeCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), (
          call,
        ) async {
          nativeCalls.add(call.method);
          return call.method == 'isSupported' ? true : '{"ok":true}';
        });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), null);
    dir.deleteSync(recursive: true);
    await fx.close();
  });

  testWidgets(
    'with a model active the report explanation is the template summary and the model is not called',
    (tester) async {
      await fx.report(
        'r1',
        DateTime(2026, 11, 12),
        (id) => [
          fx.labObservation(
            'Hemoglobin',
            DateTime(2026, 11, 12),
            11.2,
            'g/dL',
            low: 12,
            high: 16,
            reportId: id,
          ),
        ],
      );
      final facts = await fx.reportFacts('r1');
      final modelFile = File('${dir.path}/model.gguf')
        ..writeAsBytesSync([1, 2, 3]);
      final runtime = MethodChannelLocalLlmRuntime();
      await tester.runAsync(
        () => runtime.setActiveModel(
          LocalModelCatalog.builtIn.first,
          modelFile.path,
        ),
      );
      addTearDown(runtime.dispose);
      nativeCalls.clear();

      await tester.pumpWidget(
        VitArcaProviderScope(
          overrides: [
            localLlmRuntimeProvider.overrideWithValue(runtime),
            labTestKnowledgePortProvider.overrideWith(
              (ref) async => fx.knowledge,
            ),
            factsDocumentBuilderPortProvider.overrideWith(
              (ref) async => fx.builder,
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ReportExplanationSection(profileId: 'p1', reportId: 'r1'),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('explain_report_button')));
      await tester.pumpAndSettle();

      expect(find.text(templateReportSummary(facts)), findsOneWidget);
      expect(find.text(explanationDisclaimer), findsOneWidget);
      expect(nativeCalls.where((m) => m.startsWith('generate')), isEmpty);
    },
  );
}
