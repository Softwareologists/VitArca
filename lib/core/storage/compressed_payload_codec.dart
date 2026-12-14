import 'dart:convert';
import 'dart:typed_data';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/compression_codec.dart';
import 'package:open_health/core/utils/result.dart';

class CompressedPayloadCodec {
  const CompressedPayloadCodec(this._codec);

  final CompressionCodec _codec;

  Future<Result<Uint8List>> encodeJson(
    Map<String, Object?> jsonMap, {
    int level = 3,
  }) async {
    try {
      final rawBytes = utf8.encode(jsonEncode(jsonMap));
      return await _codec.compress(Uint8List.fromList(rawBytes), level: level);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to encode JSON payload: $error', cause: error),
      );
    }
  }

  Future<Result<Map<String, Object?>>> decodeJson(Uint8List compressed) async {
    final decompressed = await _codec.decompress(compressed);
    return decompressed.when(
      success: (bytes) {
        try {
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is! Map<String, Object?>) {
            return const Failure(
              StorageFailure('Decoded payload is not a JSON object.'),
            );
          }
          return Success(decoded);
        } catch (error) {
          return Failure(
            StorageFailure(
              'Failed to decode JSON payload: $error',
              cause: error,
            ),
          );
        }
      },
      failure: Failure.new,
    );
  }
}
