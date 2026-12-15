import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/features/health_sync/domain/health_sync_service.dart';

final healthSyncServicePortProvider = Provider<HealthSyncService?>(
  (ref) => null,
);

String formatClinicalHookLabel(String hookId, {String? fallback}) {
  return switch (hookId) {
    'health_connect.medical_records' => 'Clinical Medical Records',
    'healthkit.clinical_records' => 'Apple Health Clinical Records',
    _ => fallback ?? hookId,
  };
}
