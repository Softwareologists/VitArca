import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/app/theme.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/health_sync/drift_health_sync_state_store.dart';
import 'package:vitarca/core/health_sync/health_data_type_registry.dart';
import 'package:vitarca/core/health_sync/health_platform_adapter.dart';
import 'package:vitarca/core/health_sync/health_record.dart';
import 'package:vitarca/core/health_sync/health_sync_orchestrator.dart';
import 'package:vitarca/core/health_sync/health_sync_preferences.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/health_sync/domain/health_sync_service.dart';
import 'package:vitarca/features/health_sync/presentation/health_sync_controller.dart';
import 'package:vitarca/features/health_sync/presentation/health_sync_screen.dart';

import '../../support/fake_health_platform_adapter.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;
  late FakeHealthPlatformAdapter adapter;
  late HealthSyncService service;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_health_sync_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'sync_ui.db')),
        passphrase: 'health-sync-ui-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    await repository.savePatient(
      const FhirPatient(
        id: 'p-ui-1',
        displayName: 'Ananya Rao',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'VitArca',
        ),
      ),
    );
    adapter = FakeHealthPlatformAdapter();
    final registry = HealthDataTypeRegistry.standard();
    final stateStore = DriftHealthSyncStateStore(db);
    final preferences = HealthSyncPreferencesRepository(stateStore);
    final orchestrator = HealthSyncOrchestrator(
      registry: registry,
      repository: repository,
      store: stateStore,
      preferences: preferences,
      normalizer: MetricNormalizer(),
      clock: () => DateTime.utc(2026, 12, 15, 14, 30),
    );
    service = HealthSyncService(
      adapter: adapter,
      registry: registry,
      preferences: preferences,
      orchestrator: orchestrator,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildScreen({Future<void> Function()? onDataSynced}) {
    return VitArcaProviderScope(
      overrides: [healthSyncServicePortProvider.overrideWithValue(service)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: HealthSyncScreen(profileId: 'p-ui-1', onDataSynced: onDataSynced),
      ),
    );
  }

  testWidgets(
    'renders health types, toggles import/export, syncs records to DB, and updates status',
    (tester) async {
      adapter.addRecord(
        'Weight',
        HealthRecord(
          typeId: 'body_weight',
          platformRecordId: 'w-ui-1',
          time: DateTime.utc(2026, 12, 14, 8),
          value: 67.4,
          unit: 'kg',
          sourceApp: 'Withings',
        ),
      );
      var syncedCallbacks = 0;

      await tester.pumpWidget(
        buildScreen(onDataSynced: () async => syncedCallbacks++),
      );
      await tester.pumpAndSettle();

      expect(find.text('Health Connect'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Not synced yet'), findsOneWidget);
      expect(find.text('Heart rate'), findsOneWidget);
      expect(find.text('Blood pressure'), findsOneWidget);
      expect(find.text('Body weight'), findsOneWidget);
      expect(find.text('Steps'), findsOneWidget);
      expect(find.text('Import only'), findsNWidgets(9));
      expect(
        find.text(
          'Used only to show the cycle day next to hormone and iron results. '
          'Stays on this device.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('health_sync_export_BloodPressure')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('health_sync_export_Steps')),
        findsNothing,
      );

      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);

      final weightImportSwitch = find.byKey(
        const ValueKey('health_sync_import_Weight'),
      );
      await tester.ensureVisible(weightImportSwitch);
      await tester.tap(weightImportSwitch);
      await tester.pumpAndSettle();

      await tester.ensureVisible(syncButton);
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNotNull);
      await tester.tap(syncButton);
      await tester.pumpAndSettle();

      expect(syncedCallbacks, 1);
      expect(find.textContaining('1 imported'), findsWidgets);

      final stored = (await repository.listObservationsForProfile(
        'p-ui-1',
      ) as Success<List<dynamic>>).value;
      expect(stored, hasLength(1));
    },
  );

  testWidgets(
    'shows Permission needed badge and Grant Permissions button when denied, then recovers when granted',
    (tester) async {
      adapter.denyPermissionRequests = true;
      adapter.addRecord(
        'Weight',
        HealthRecord(
          typeId: 'body_weight',
          platformRecordId: 'w-ui-2',
          time: DateTime.utc(2026, 12, 14, 9),
          value: 72.0,
          unit: 'kg',
        ),
      );

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final weightImportSwitch = find.byKey(
        const ValueKey('health_sync_import_Weight'),
      );
      await tester.ensureVisible(weightImportSwitch);
      await tester.tap(weightImportSwitch);
      await tester.pumpAndSettle();

      expect(find.text('Permission needed'), findsOneWidget);
      final grantButton = find.byKey(
        const ValueKey('health_sync_grant_permissions_button'),
      );
      expect(grantButton, findsOneWidget);

      adapter.denyPermissionRequests = false;
      await tester.ensureVisible(grantButton);
      await tester.tap(grantButton);
      await tester.pumpAndSettle();

      expect(find.text('Permission needed'), findsNothing);
      expect(grantButton, findsNothing);

      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      await tester.ensureVisible(syncButton);
      await tester.tap(syncButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('1 imported'), findsWidgets);
    },
  );

  testWidgets(
    'shows degraded guidance and disables Sync Now when platform is not installed',
    (tester) async {
      adapter.availability = HealthPlatformAvailability.notInstalled;

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('Not installed'), findsOneWidget);
      expect(
        find.textContaining('Health Connect is not installed on this device'),
        findsOneWidget,
      );
      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);
    },
  );

  test('enforces clean architecture boundaries in health_sync feature', () {
    final domainFile = File(
      'lib/features/health_sync/domain/health_sync_service.dart',
    ).readAsStringSync();
    expect(domainFile, isNot(contains('package:flutter')));
    expect(domainFile, isNot(contains('package:drift')));
    expect(domainFile, isNot(contains('/data/')));

    for (final path in [
      'lib/features/health_sync/presentation/health_sync_controller.dart',
      'lib/features/health_sync/presentation/health_sync_screen.dart',
    ]) {
      final contents = File(path).readAsStringSync();
      expect(contents, isNot(contains('/data/')), reason: path);
    }
  });
}
