import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/features/health_sync/domain/health_sync_service.dart';

export 'package:phr/features/health_sync/domain/health_sync_service.dart'
    show formatClinicalHookLabel;

final healthSyncServicePortProvider = Provider<HealthSyncService?>(
  (ref) => null,
);
