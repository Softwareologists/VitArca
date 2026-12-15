import 'package:vitarca/core/fhir/fhir_provenance.dart';

enum HealthPlatform {
  healthConnect(
    wireValue: 'health_connect',
    displayName: 'Health Connect',
    sourceType: RecordSourceType.healthConnect,
  ),
  healthKit(
    wireValue: 'healthkit',
    displayName: 'Apple Health',
    sourceType: RecordSourceType.healthKit,
  );

  const HealthPlatform({
    required this.wireValue,
    required this.displayName,
    required this.sourceType,
  });

  final String wireValue;
  final String displayName;
  final RecordSourceType sourceType;
}

enum HealthSyncDirection { import, export }
