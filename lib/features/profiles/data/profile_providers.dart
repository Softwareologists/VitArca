import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/storage/storage_providers.dart';
import 'package:open_health/features/profiles/data/drift_profile_repository.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/profiles/domain/profile_service.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => DriftProfileRepository(
    db: ref.watch(appDatabaseProvider),
    payloadCodec: ref.watch(compressedPayloadCodecProvider),
    attachmentStore: ref.watch(attachmentBlobStoreProvider),
  ),
);

final profileServiceProvider = Provider<ProfileService>(
  (ref) => ProfileService(repository: ref.watch(profileRepositoryProvider)),
);
