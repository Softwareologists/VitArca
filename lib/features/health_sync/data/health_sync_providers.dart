import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
import 'package:phr/core/health_sync/drift_health_sync_state_store.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/features/health_sync/data/health_connect_adapter.dart';
import 'package:phr/features/health_sync/data/health_kit_adapter.dart';
import 'package:phr/features/health_sync/data/unsupported_health_platform_adapter.dart';
import 'package:phr/features/health_sync/domain/health_sync_service.dart';

final healthDataTypeRegistryProvider = Provider<HealthDataTypeRegistry>(
  (ref) => HealthDataTypeRegistry.standard(),
);

final healthSyncStateStoreProvider = Provider<HealthSyncStateStore>(
  (ref) => DriftHealthSyncStateStore(ref.watch(appDatabaseProvider)),
);

final healthSyncPreferencesRepositoryProvider =
    Provider<HealthSyncPreferencesRepository>(
      (ref) => HealthSyncPreferencesRepository(
        ref.watch(healthSyncStateStoreProvider),
      ),
    );

final healthSyncOrchestratorProvider = Provider<HealthSyncOrchestrator>(
  (ref) => HealthSyncOrchestrator(
    registry: ref.watch(healthDataTypeRegistryProvider),
    repository: ref.watch(fhirRecordRepositoryProvider),
    store: ref.watch(healthSyncStateStoreProvider),
    preferences: ref.watch(healthSyncPreferencesRepositoryProvider),
    normalizer: ref.watch(metricNormalizerProvider),
  ),
);

final healthPlatformAdapterProvider = Provider<HealthPlatformAdapter>((ref) {
  if (Platform.isAndroid) {
    return HealthConnectAdapter();
  }
  if (Platform.isIOS) {
    return HealthKitAdapter();
  }
  return const UnsupportedHealthPlatformAdapter();
});

final healthSyncServiceProvider = Provider<HealthSyncService>(
  (ref) => HealthSyncService(
    adapter: ref.watch(healthPlatformAdapterProvider),
    registry: ref.watch(healthDataTypeRegistryProvider),
    preferences: ref.watch(healthSyncPreferencesRepositoryProvider),
    orchestrator: ref.watch(healthSyncOrchestratorProvider),
  ),
);
