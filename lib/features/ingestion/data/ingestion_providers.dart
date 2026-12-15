import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/fhir/fhir_providers.dart';
import 'package:open_health/core/storage/storage_providers.dart';
import 'package:open_health/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:open_health/features/ingestion/data/method_channel_pdf_file_picker.dart';
import 'package:open_health/features/ingestion/data/pdfrx_pdf_engine.dart';
import 'package:open_health/features/ingestion/domain/pdf_engine.dart';
import 'package:open_health/features/ingestion/domain/pdf_file_picker.dart';
import 'package:open_health/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:open_health/features/ingestion/domain/pdf_retention_policy.dart';

final pdfEngineProvider = Provider<PdfEngine>((ref) => PdfrxPdfEngine());

final pdfFilePickerProvider = Provider<PdfFilePicker>(
  (ref) => MethodChannelPdfFilePicker(),
);

final pdfRetentionSettingsRepositoryProvider =
    Provider<PdfRetentionSettingsRepository>(
      (ref) =>
          DriftPdfRetentionSettingsRepository(ref.watch(appDatabaseProvider)),
    );

final pdfIngestionServiceProvider = Provider<PdfIngestionService>(
  (ref) => PdfIngestionService(
    engine: ref.watch(pdfEngineProvider),
    retentionSettings: ref.watch(pdfRetentionSettingsRepositoryProvider),
    blobStore: ref.watch(attachmentBlobStoreProvider),
    recordRepository: ref.watch(fhirRecordRepositoryProvider),
  ),
);
