import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';
import 'package:vitarca/core/normalization/match_rule_providers.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/normalization/metric_resolver.dart';
import 'package:vitarca/features/parsing/domain/byok_models.dart';
import 'package:vitarca/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:vitarca/core/normalization/drift_unit_preferences_repository.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/core/security/method_channel_secure_key_store.dart';
import 'package:vitarca/core/security/security_providers.dart';
import 'package:vitarca/core/security/vault_key_manager.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/data/backup_providers.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_service.dart';
import 'package:vitarca/features/backup/domain/encrypted_backup_service.dart';
import 'package:vitarca/features/backup/domain/fhir_bundle_service.dart';
import 'package:vitarca/features/backup/presentation/backup_controller.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_controller.dart';
import 'package:vitarca/features/health_sync/data/health_sync_providers.dart';
import 'package:vitarca/features/health_sync/presentation/health_sync_controller.dart';
import 'package:vitarca/features/import/domain/metric_match_ai.dart';
import 'package:vitarca/features/import/domain/report_import_workflow_service.dart';
import 'package:vitarca/features/import/presentation/pdf_import_controller.dart';
import 'package:vitarca/features/ingestion/data/ingestion_providers.dart';
import 'package:vitarca/features/parsing/data/parsing_providers.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';
import 'package:vitarca/features/parsing/presentation/learned_templates_controller.dart';
import 'package:vitarca/features/pdf_report/data/method_channel_pdf_share_port.dart';
import 'package:vitarca/features/pdf_report/data/pdf_report_providers.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_service.dart';
import 'package:vitarca/features/pdf_report/domain/unified_report_aggregator.dart';
import 'package:vitarca/features/pdf_report/presentation/pdf_report_controller.dart';
import 'package:vitarca/features/profiles/data/profile_providers.dart';
import 'package:vitarca/features/profiles/presentation/profiles_controller.dart';
import 'package:vitarca/features/qr_transfer/data/qr_transfer_providers.dart';
import 'package:vitarca/features/qr_transfer/presentation/qr_transfer_controller.dart';
import 'package:vitarca/features/records/presentation/records_controller.dart';
import 'package:vitarca/features/security/data/security_feature_providers.dart';
import 'package:vitarca/features/security/presentation/app_lock_controller.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<List<Override>> createAppOverrides() async {
  final docsDir = await getApplicationDocumentsDirectory();
  final supportDir = await getApplicationSupportDirectory();
  final keyStore = MethodChannelSecureKeyStore();
  final vaultKeyManager = VaultKeyManager(
    keyStore: keyStore,
    legacyFallbackFile: File(p.join(supportDir.path, '.vault_key')),
    allowLegacyFileFallback: !Platform.isAndroid && !Platform.isIOS,
  );
  final keyResult = await vaultKeyManager.getOrCreateDatabaseKey();
  final passphrase = switch (keyResult) {
    Success<String>(value: final value) => value,
    Failure<String>(error: final error) => throw StateError(error.message),
  };

  final executor = await openEncryptedExecutor(
    file: File(p.join(docsDir.path, 'vitarca.db')),
    passphrase: passphrase,
  );
  final db = AppDatabase(executor);

  return [
    appDatabaseProvider.overrideWithValue(db),
    secureKeyStoreProvider.overrideWithValue(keyStore),
    vaultKeyManagerProvider.overrideWithValue(vaultKeyManager),
    appLockServicePortProvider.overrideWith(
      (ref) => ref.watch(appLockServiceProvider),
    ),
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
    backupFilePortProvider.overrideWith(
      (ref) => ref.watch(backupFilePortConcreteProvider),
    ),
    fhirBundleServicePortProvider.overrideWith(
      (ref) => FhirBundleService(
        fhirRepository: ref.watch(fhirRecordRepositoryProvider),
        profileRepository: ref.watch(profileRepositoryProvider),
        attachmentStore: ref.watch(attachmentBlobStoreProvider),
      ),
    ),
    encryptedBackupServicePortProvider.overrideWith(
      (ref) => EncryptedBackupService(
        fhirBundleService: ref.watch(fhirBundleServicePortProvider),
        profileRepository: ref.watch(profileRepositoryProvider),
        attachmentStore: ref.watch(attachmentBlobStoreProvider),
        compressionCodec: ref.watch(compressionCodecProvider),
        matchRules: ref.watch(matchRuleServiceProvider),
      ),
    ),
    cloudBackupServicePortProvider.overrideWith((ref) {
      final service = CloudBackupService(
        encryptedBackupService: ref.watch(encryptedBackupServicePortProvider),
        providers: {
          CloudBackupBackend.googleDrive: ref.watch(googleDriveBackupProvider),
          CloudBackupBackend.icloudDrive: ref.watch(icloudDriveBackupProvider),
        },
        settingsStore: ref.watch(cloudBackupSettingsStoreProvider),
        secureKeyStore: ref.watch(secureKeyStoreProvider),
        networkStatusPort: ref.watch(networkStatusPortProvider),
      );
      ref.onDispose(service.dispose);
      return service;
    }),
    healthSyncServicePortProvider.overrideWith(
      (ref) => ref.watch(healthSyncServiceProvider),
    ),
    pdfReportServicePortProvider.overrideWith(
      (ref) => PdfReportService(
        aggregator: UnifiedReportAggregator(
          recordRepository: ref.watch(fhirRecordRepositoryProvider),
          profileRepository: ref.watch(profileRepositoryProvider),
          metricNormalizer: ref.watch(metricNormalizerProvider),
          formatter: ref.watch(metricDisplayFormatterProvider),
          knowledgeBase: ref.watch(loincKnowledgeBaseProvider).value,
        ),
        renderer: ref.watch(pdfReportRendererProvider),
      ),
    ),
    pdfSharePortProvider.overrideWith(
      (ref) => MethodChannelPdfSharePort(
        filePort: ref.watch(backupFilePortConcreteProvider),
      ),
    ),
    qrFhirBundleServicePortProvider.overrideWith(
      (ref) => ref.watch(fhirBundleServicePortProvider),
    ),
    qrTransferCodecPortProvider.overrideWith(
      (ref) => ref.watch(qrTransferCodecProvider),
    ),
    qrScannerPortProvider.overrideWith(
      (ref) => ref.watch(qrScannerConcreteProvider),
    ),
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
        ocrDocumentEnricher: OcrDocumentEnricher(
          pdfEngine: ref.watch(pdfEngineProvider),
          ocrEngine: ref.watch(ocrEngineProvider),
        ),
        knowledgeBase: () => ref.read(loincKnowledgeBaseProvider.future),
        matchAdvisor: MetricMatchAiAdvisor(generator: () => _matchModel(ref)),
        customMetrics: () => _customMetricCandidates(ref),
      ),
    ),
  ];
}

/// The model for test name suggestions: BYOK whenever it is set up and
/// consented to, otherwise the on-device model when it is loaded.
Future<LlmStructuredJsonGenerator?> _matchModel(Ref ref) async {
  final settings = ref.read(byokSettingsRepositoryProvider);
  final config = await settings.loadConfig();
  if (config is Success<ByokConfig> &&
      config.value.isEnabled &&
      config.value.privacyConsentAccepted) {
    final key = await settings.readApiKey(config.value.provider);
    final apiKey = key is Success<String?> ? key.value : null;
    if (apiKey != null && apiKey.isNotEmpty) {
      final client = ref.read(byokLlmClientProvider);
      return ({
        required String systemPrompt,
        required String userPrompt,
        required String jsonSchema,
      }) => client.generateStructuredJson(
        config: config.value,
        apiKey: apiKey,
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        jsonSchema: jsonSchema,
      );
    }
  }
  final local = ref.read(localLlmRuntimeProvider);
  await local.ready;
  if (local.isAvailable) return local.generateStructuredJson;
  return null;
}

/// The active profile's tests outside the catalog, as match candidates.
Future<List<MatchCandidate>> _customMetricCandidates(Ref ref) async {
  final profileId = ref.read(activeProfileProvider)?.id;
  if (profileId == null) return const [];
  final overviews = await ref
      .read(fhirRecordRepositoryProvider)
      .listMetricSeriesOverviews(profileId);
  if (overviews is! Success<List<ProfileMetricOverview>>) return const [];
  final normalizer = ref.read(metricNormalizerProvider);
  return [
    for (final overview in overviews.value)
      if (normalizer.definitionForCode(overview.canonicalCode) == null)
        MatchCandidate(
          code: overview.canonicalCode,
          name: overview.displayName,
          tier: MatchTier.fuzzy,
        ),
  ];
}
