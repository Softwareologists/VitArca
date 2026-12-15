import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_record_repository.dart';

final fhirRecordRepositoryPortProvider = Provider<FhirRecordRepository>(
  (ref) => throw UnimplementedError(
    'fhirRecordRepositoryPortProvider must be overridden with a FhirRecordRepository.',
  ),
);
