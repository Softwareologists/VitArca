import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

class StoredAttachmentMeta extends Equatable {
  const StoredAttachmentMeta({
    required this.sha256,
    required this.mimeType,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.compressionAlgo,
    required this.deduplicated,
  });

  final String sha256;
  final String mimeType;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final String compressionAlgo;
  final bool deduplicated;

  @override
  List<Object?> get props => [
    sha256,
    mimeType,
    originalSizeBytes,
    compressedSizeBytes,
    compressionAlgo,
    deduplicated,
  ];
}

abstract class AttachmentStore {
  Future<Result<StoredAttachmentMeta>> put({
    required Uint8List bytes,
    required String mimeType,
  });

  Future<Result<Uint8List>> get(String contentSha256);

  Future<Result<StoredAttachmentMeta?>> getMetadata(String contentSha256);

  Future<Result<bool>> deleteIfUnreferenced(String contentSha256);
}
