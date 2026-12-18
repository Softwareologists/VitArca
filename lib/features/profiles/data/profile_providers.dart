import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';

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
