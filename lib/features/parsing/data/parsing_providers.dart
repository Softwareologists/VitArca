import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/fhir/fhir_providers.dart';
import 'package:open_health/core/storage/storage_providers.dart';
import 'package:open_health/features/ingestion/data/ingestion_providers.dart';
import 'package:open_health/features/parsing/data/file_local_model_manager.dart';
import 'package:open_health/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:open_health/features/parsing/data/mlkit_ocr_engine.dart';
import 'package:open_health/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/local_llm_extractor.dart';
import 'package:open_health/features/parsing/domain/local_model_models.dart';
import 'package:open_health/features/parsing/domain/ocr_engine.dart';
import 'package:open_health/features/parsing/domain/parsing_pipeline.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final localModelManagerProvider = FutureProvider<LocalModelManager>((
  ref,
) async {
  final dir = await getApplicationSupportDirectory();
  final manager = FileLocalModelManager(
    modelsDir: Directory(p.join(dir.path, 'models')),
    db: ref.watch(appDatabaseProvider),
  );
  ref.onDispose(manager.dispose);
  return manager;
});

final ocrEngineProvider = Provider<OcrEngine>((ref) => MlKitOcrEngine());

final ocrDocumentEnricherProvider = Provider<OcrDocumentEnricher>(
  (ref) => OcrDocumentEnricher(
    pdfEngine: ref.watch(pdfEngineProvider),
    ocrEngine: ref.watch(ocrEngineProvider),
  ),
);

final llmExtractionJsonParserProvider = Provider<LlmExtractionJsonParser>(
  (ref) => LlmExtractionJsonParser(ref.watch(metricNormalizerProvider)),
);

final localLlmRuntimeProvider = Provider<LocalLlmRuntime>(
  (ref) => MethodChannelLocalLlmRuntime(),
);

final localLlmExtractorProvider = Provider<LocalLlmExtractor>(
  (ref) => LocalLlmExtractor(
    runtime: ref.watch(localLlmRuntimeProvider),
    jsonParser: ref.watch(llmExtractionJsonParserProvider),
  ),
);

final heuristicReportExtractorProvider = Provider<HeuristicReportExtractor>(
  (ref) => HeuristicReportExtractor(ref.watch(metricNormalizerProvider)),
);

final parsingPipelineProvider = Provider<ParsingPipeline>(
  (ref) => ParsingPipeline(
    extractors: [
      ref.watch(localLlmExtractorProvider),
      ref.watch(heuristicReportExtractorProvider),
    ],
  ),
);

final draftToFhirMapperProvider = Provider<DraftToFhirMapper>(
  (ref) => DraftToFhirMapper(ref.watch(metricNormalizerProvider)),
);
