import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/storage/attachment_store.dart';
import 'package:vitarca/core/storage/compression_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/utils/result.dart';

export 'package:vitarca/core/storage/attachment_store.dart';

class AttachmentBlobStore implements AttachmentStore {
  const AttachmentBlobStore(this._db, this._codec);

  final AppDatabase _db;
  final CompressionCodec _codec;

  @override
  Future<Result<StoredAttachmentMeta>> put({
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final hash = sha256.convert(bytes).toString();
    try {
      final existing = await (_db.select(
        _db.attachments,
      )..where((row) => row.sha256.equals(hash))).getSingleOrNull();

      if (existing != null) {
        return Success(
          StoredAttachmentMeta(
            sha256: existing.sha256,
            mimeType: existing.mimeType,
            originalSizeBytes: existing.originalSizeBytes,
            compressedSizeBytes: existing.compressedSizeBytes,
            compressionAlgo: existing.compressionAlgo,
            deduplicated: true,
          ),
        );
      }

      final compressedResult = await _codec.compress(bytes);
      return await compressedResult.when(
        success: (compressed) async {
          final now = DateTime.now().millisecondsSinceEpoch;
          await _db
              .into(_db.attachments)
              .insert(
                AttachmentsCompanion.insert(
                  sha256: hash,
                  mimeType: mimeType,
                  originalSizeBytes: bytes.length,
                  compressedSizeBytes: compressed.length,
                  compressionAlgo: _codec.algorithmId,
                  compressedData: compressed,
                  createdAt: now,
                ),
              );
          return Success(
            StoredAttachmentMeta(
              sha256: hash,
              mimeType: mimeType,
              originalSizeBytes: bytes.length,
              compressedSizeBytes: compressed.length,
              compressionAlgo: _codec.algorithmId,
              deduplicated: false,
            ),
          );
        },
        failure: Failure.new,
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to store attachment: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<Uint8List>> get(String contentSha256) async {
    try {
      final row = await (_db.select(
        _db.attachments,
      )..where((a) => a.sha256.equals(contentSha256))).getSingleOrNull();
      if (row == null) {
        return Failure(
          StorageFailure('Attachment not found for sha256=$contentSha256'),
        );
      }
      return await _codec.decompress(row.compressedData);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to read attachment: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<StoredAttachmentMeta?>> getMetadata(
    String contentSha256,
  ) async {
    try {
      final row =
          await (_db.selectOnly(_db.attachments)
                ..addColumns([
                  _db.attachments.sha256,
                  _db.attachments.mimeType,
                  _db.attachments.originalSizeBytes,
                  _db.attachments.compressedSizeBytes,
                  _db.attachments.compressionAlgo,
                ])
                ..where(_db.attachments.sha256.equals(contentSha256)))
              .getSingleOrNull();
      if (row == null) return const Success(null);
      return Success(
        StoredAttachmentMeta(
          sha256: row.read(_db.attachments.sha256)!,
          mimeType: row.read(_db.attachments.mimeType)!,
          originalSizeBytes: row.read(_db.attachments.originalSizeBytes)!,
          compressedSizeBytes: row.read(_db.attachments.compressedSizeBytes)!,
          compressionAlgo: row.read(_db.attachments.compressionAlgo)!,
          deduplicated: false,
        ),
      );
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read attachment metadata: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<bool>> deleteIfUnreferenced(String contentSha256) async {
    try {
      final deletedCount = await _db.transaction(() async {
        final referencingReports =
            await (_db.select(_db.reports)
                  ..where((r) => r.attachmentSha256.equals(contentSha256))
                  ..limit(1))
                .get();
        if (referencingReports.isNotEmpty) {
          return 0;
        }
        return (_db.delete(
          _db.attachments,
        )..where((a) => a.sha256.equals(contentSha256))).go();
      });
      return Success(deletedCount > 0);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to prune attachment: $error', cause: error),
      );
    }
  }
}
