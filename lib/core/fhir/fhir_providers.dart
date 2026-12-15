import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/storage/storage_providers.dart';

final metricNormalizerProvider = Provider<MetricNormalizer>(
  (ref) => MetricNormalizer(),
);

final fhirRecordRepositoryProvider = Provider<FhirRecordRepository>(
  (ref) => DriftFhirRecordRepository(
    db: ref.watch(appDatabaseProvider),
    payloadCodec: ref.watch(compressedPayloadCodecProvider),
    normalizer: ref.watch(metricNormalizerProvider),
  ),
);
