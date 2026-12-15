import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/data/drift_layout_template_repository.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_controller.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_screen.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftLayoutTemplateRepository repository;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_tpl_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'templates_ui.db')),
        passphrase: 'template-ui-test-key',
        runInBackground: false,
      ),
    );
    repository = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        layoutTemplateRepositoryPortProvider.overrideWithValue(repository),
      ],
      child: const MaterialApp(home: LearnedTemplatesScreen()),
    );
  }

  testWidgets(
    'displays empty state, lists learned templates, deletes single template, and resets all',
    (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('No learned lab templates yet'), findsOneWidget);
      expect(find.text('Reset All'), findsNothing);

      final t1 = LearnedLayoutTemplate(
        id: 'tpl-quest-1',
        vendorName: 'Quest Diagnostics',
        layoutHash: '11112222333344445555666677778888',
        delimiter: TemplateDelimiter.pipe,
        expectedColumnCount: 4,
        headerColumns: const ['test', 'result', 'unit', 'reference'],
        columnBuckets: const [1, 4, 6, 8],
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          unitColumn: 2,
          referenceColumn: 3,
        ),
        labelRules: const {},
        confirmedCount: 1,
        updatedAt: DateTime.utc(2026, 4, 1),
      );
      final t2 = LearnedLayoutTemplate(
        id: 'tpl-labcorp-2',
        vendorName: 'LabCorp',
        layoutHash: 'aaaabbbbccccddddeeeeffff00001111',
        delimiter: TemplateDelimiter.multiSpace,
        expectedColumnCount: 3,
        headerColumns: const ['analyte', 'value', 'units'],
        columnBuckets: const [1, 5, 8],
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          unitColumn: 2,
        ),
        labelRules: const {},
        confirmedCount: 1,
        updatedAt: DateTime.utc(2026, 4, 2),
      );

      await repository.upsertConfirmedTemplate(t1);
      await repository.upsertConfirmedTemplate(t1);
      await repository.upsertConfirmedTemplate(t2);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Quest Diagnostics'), findsOneWidget);
      expect(find.text('LabCorp'), findsOneWidget);
      expect(find.textContaining('Confirmed 2x'), findsOneWidget);
      expect(find.textContaining('Confirmed 1x'), findsOneWidget);
      expect(find.text('Reset All'), findsOneWidget);

      // Delete LabCorp via confirmation dialog.
      await tester.tap(find.byTooltip('Reset template').first);
      await tester.pumpAndSettle();
      expect(find.text('Reset Template'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
      await tester.pumpAndSettle();

      expect(find.text('LabCorp'), findsNothing);
      expect(find.text('Quest Diagnostics'), findsOneWidget);
      final afterSingleDelete =
          (await repository.listAll() as Success<List<LearnedLayoutTemplate>>)
              .value;
      expect(afterSingleDelete, hasLength(1));
      expect(afterSingleDelete.single.vendorName, equals('Quest Diagnostics'));

      // Reset All via confirmation dialog.
      await tester.tap(find.text('Reset All'));
      await tester.pumpAndSettle();
      expect(find.text('Reset All Templates'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reset All'));
      await tester.pumpAndSettle();

      expect(find.text('No learned lab templates yet'), findsOneWidget);
      final afterResetAll =
          (await repository.listAll() as Success<List<LearnedLayoutTemplate>>)
              .value;
      expect(afterResetAll, isEmpty);
    },
  );
}
