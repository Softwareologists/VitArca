import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/fhir/fhir_providers.dart';
import 'package:open_health/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:open_health/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:open_health/features/parsing/domain/parsing_pipeline.dart';

final heuristicReportExtractorProvider = Provider<HeuristicReportExtractor>(
  (ref) => HeuristicReportExtractor(ref.watch(metricNormalizerProvider)),
);

final parsingPipelineProvider = Provider<ParsingPipeline>(
  (ref) => ParsingPipeline(
    extractors: [ref.watch(heuristicReportExtractorProvider)],
  ),
);

final draftToFhirMapperProvider = Provider<DraftToFhirMapper>(
  (ref) => DraftToFhirMapper(ref.watch(metricNormalizerProvider)),
);
