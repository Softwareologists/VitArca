import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/storage/attachment_blob_store.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/compression_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';

final compressionCodecProvider = Provider<CompressionCodec>(
  (ref) => ZstdCompressionCodec(),
);

final compressedPayloadCodecProvider = Provider<CompressedPayloadCodec>(
  (ref) => CompressedPayloadCodec(ref.watch(compressionCodecProvider)),
);

final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError(
    'appDatabaseProvider must be overridden with an unlocked AppDatabase.',
  ),
);

final attachmentBlobStoreProvider = Provider<AttachmentBlobStore>(
  (ref) => AttachmentBlobStore(
    ref.watch(appDatabaseProvider),
    ref.watch(compressionCodecProvider),
  ),
);
