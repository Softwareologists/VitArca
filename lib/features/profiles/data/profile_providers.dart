import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/features/profiles/data/drift_profile_repository.dart';
import 'package:vitarca/features/profiles/domain/profile_models.dart';
import 'package:vitarca/features/profiles/domain/profile_service.dart';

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
