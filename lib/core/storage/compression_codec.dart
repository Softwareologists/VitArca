import 'dart:typed_data';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:zstandard/zstandard.dart';

abstract class CompressionCodec {
  String get algorithmId;

  Future<Result<Uint8List>> compress(Uint8List data, {int level = 3});

  Future<Result<Uint8List>> decompress(Uint8List compressed);
}

class ZstdCompressionCodec implements CompressionCodec {
  ZstdCompressionCodec({Zstandard? plugin}) : _plugin = plugin ?? Zstandard();

  final Zstandard _plugin;

  @override
  String get algorithmId => 'zstd';

  @override
  Future<Result<Uint8List>> compress(Uint8List data, {int level = 3}) async {
    try {
      final compressed = await _plugin.compress(data, level);
      if (compressed == null) {
        return const Failure(StorageFailure('Zstd compression returned null.'));
      }
      return Success(compressed);
    } catch (error) {
      return Failure(
        StorageFailure('Zstd compression failed: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<Uint8List>> decompress(Uint8List compressed) async {
    try {
      final decompressed = await _plugin.decompress(compressed);
      if (decompressed == null) {
        return const Failure(
          StorageFailure('Zstd decompression returned null.'),
        );
      }
      return Success(decompressed);
    } catch (error) {
      return Failure(
        StorageFailure('Zstd decompression failed: $error', cause: error),
      );
    }
  }
}
