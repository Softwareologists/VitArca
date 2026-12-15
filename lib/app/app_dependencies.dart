import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/fhir/fhir_providers.dart';
import 'package:open_health/core/normalization/drift_unit_preferences_repository.dart';
import 'package:open_health/core/normalization/unit_preferences_providers.dart';
import 'package:open_health/core/security/method_channel_secure_key_store.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/storage/storage_providers.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/import/domain/report_import_workflow_service.dart';
import 'package:open_health/features/import/presentation/pdf_import_controller.dart';
import 'package:open_health/features/ingestion/data/ingestion_providers.dart';
import 'package:open_health/features/parsing/data/parsing_providers.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_controller.dart';
import 'package:open_health/features/profiles/data/profile_providers.dart';
import 'package:open_health/features/profiles/presentation/profiles_controller.dart';
import 'package:open_health/features/records/presentation/records_controller.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const String _vaultKeyStorageName = 'openhealth_db_key_v1';

Future<List<Override>> createAppOverrides() async {
  final docsDir = await getApplicationDocumentsDirectory();
  final supportDir = await getApplicationSupportDirectory();
  final passphrase = await _resolveDatabaseKey(supportDir);

  final executor = await openEncryptedExecutor(
    file: File(p.join(docsDir.path, 'openhealth.db')),
    passphrase: passphrase,
  );
  final db = AppDatabase(executor);

  return [
    appDatabaseProvider.overrideWithValue(db),
    profileRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(profileRepositoryProvider),
    ),
    fhirRecordRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(fhirRecordRepositoryProvider),
    ),
    layoutTemplateRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(layoutTemplateRepositoryProvider),
    ),
    pdfRetentionRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(pdfRetentionSettingsRepositoryProvider),
    ),
    unitPreferencesRepositoryPortProvider.overrideWith(
      (ref) => DriftUnitPreferencesRepository(
        ref.watch(appDatabaseProvider),
        fallbackSystem: ref.watch(deviceDefaultUnitSystemProvider),
      ),
    ),
    pdfFilePickerPortProvider.overrideWith(
      (ref) => ref.watch(pdfFilePickerProvider),
    ),
    attachmentStorePortProvider.overrideWith(
      (ref) => ref.watch(attachmentBlobStoreProvider),
    ),
    pdfEnginePortProvider.overrideWith((ref) => ref.watch(pdfEngineProvider)),
    reportImportWorkflowServicePortProvider.overrideWith(
      (ref) => ReportImportWorkflowService(
        pdfIngestionService: ref.watch(pdfIngestionServiceProvider),
        parsingPipeline: ref.watch(parsingPipelineProvider),
        draftToFhirMapper: ref.watch(draftToFhirMapperProvider),
        layoutTemplateLearner: ref.watch(layoutTemplateLearnerProvider),
        retentionSettingsRepository: ref.watch(
          pdfRetentionSettingsRepositoryProvider,
        ),
        metricNormalizer: ref.watch(metricNormalizerProvider),
        ocrDocumentEnricher: ref.watch(ocrDocumentEnricherProvider),
      ),
    ),
  ];
}

Future<String> _resolveDatabaseKey(Directory supportDir) async {
  final keyStore = MethodChannelSecureKeyStore();
  final readResult = await keyStore.read(_vaultKeyStorageName);
  if (readResult is Success<String?> &&
      readResult.value != null &&
      readResult.value!.isNotEmpty) {
    return readResult.value!;
  }

  final fallbackFile = File(p.join(supportDir.path, '.vault_key'));
  if (await fallbackFile.exists()) {
    final existing = (await fallbackFile.readAsString()).trim();
    if (existing.isNotEmpty) {
      return existing;
    }
  }

  final generated = _generateHexKey();
  final writeResult = await keyStore.write(_vaultKeyStorageName, generated);
  if (writeResult is Success<void>) {
    return generated;
  }

  await fallbackFile.parent.create(recursive: true);
  await fallbackFile.writeAsString(generated, flush: true);
  return generated;
}

String _generateHexKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
