import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/compression_codec.dart';
import 'package:open_health/core/utils/result.dart';

typedef _ZstdCompressBoundNative = Size Function(Size srcSize);
typedef _ZstdCompressBoundDart = int Function(int srcSize);

typedef _ZstdCompressNative = Size Function(
  Pointer<Void> dst,
  Size dstCapacity,
  Pointer<Void> src,
  Size srcSize,
  Int32 compressionLevel,
);
typedef _ZstdCompressDart = int Function(
  Pointer<Void> dst,
  int dstCapacity,
  Pointer<Void> src,
  int srcSize,
  int compressionLevel,
);

typedef _ZstdGetFrameContentSizeNative = Uint64 Function(
  Pointer<Void> src,
  Size srcSize,
);
typedef _ZstdGetFrameContentSizeDart = int Function(
  Pointer<Void> src,
  int srcSize,
);

typedef _ZstdDecompressNative = Size Function(
  Pointer<Void> dst,
  Size dstCapacity,
  Pointer<Void> src,
  Size srcSize,
);
typedef _ZstdDecompressDart = int Function(
  Pointer<Void> dst,
  int dstCapacity,
  Pointer<Void> src,
  int srcSize,
);

typedef _ZstdIsErrorNative = UnsignedInt Function(Size code);
typedef _ZstdIsErrorDart = int Function(int code);

typedef _ZstdGetErrorNameNative = Pointer<Utf8> Function(Size code);
typedef _ZstdGetErrorNameDart = Pointer<Utf8> Function(int code);

class HostZstdCompressionCodec implements CompressionCodec {
  HostZstdCompressionCodec() : _ffi = _HostZstdFfi.open();

  final _HostZstdFfi _ffi;

  @override
  String get algorithmId => 'zstd';

  @override
  Future<Result<Uint8List>> compress(Uint8List data, {int level = 3}) async {
    try {
      return Success(_ffi.compress(data, level: level));
    } catch (error) {
      return Failure(
        StorageFailure('Zstd compression failed: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<Uint8List>> decompress(Uint8List compressed) async {
    try {
      return Success(_ffi.decompress(compressed));
    } catch (error) {
      return Failure(
        StorageFailure('Zstd decompression failed: $error', cause: error),
      );
    }
  }
}

class _HostZstdFfi {
  _HostZstdFfi._(DynamicLibrary lib)
    : _compressBound = lib
          .lookupFunction<_ZstdCompressBoundNative, _ZstdCompressBoundDart>(
            'ZSTD_compressBound',
          ),
      _compress = lib.lookupFunction<_ZstdCompressNative, _ZstdCompressDart>(
        'ZSTD_compress',
      ),
      _getFrameContentSize = lib
          .lookupFunction<
            _ZstdGetFrameContentSizeNative,
            _ZstdGetFrameContentSizeDart
          >('ZSTD_getFrameContentSize'),
      _decompress = lib
          .lookupFunction<_ZstdDecompressNative, _ZstdDecompressDart>(
            'ZSTD_decompress',
          ),
      _isError = lib.lookupFunction<_ZstdIsErrorNative, _ZstdIsErrorDart>(
        'ZSTD_isError',
      ),
      _getErrorName = lib
          .lookupFunction<_ZstdGetErrorNameNative, _ZstdGetErrorNameDart>(
            'ZSTD_getErrorName',
          );

  static const int _maxDecompressedBytes = 256 * 1024 * 1024;
  static _HostZstdFfi? _instance;

  final _ZstdCompressBoundDart _compressBound;
  final _ZstdCompressDart _compress;
  final _ZstdGetFrameContentSizeDart _getFrameContentSize;
  final _ZstdDecompressDart _decompress;
  final _ZstdIsErrorDart _isError;
  final _ZstdGetErrorNameDart _getErrorName;

  factory _HostZstdFfi.open() {
    if (_instance != null) return _instance!;
    for (final name in const ['libzstd.so.1', 'libzstd.so']) {
      try {
        _instance = _HostZstdFfi._(DynamicLibrary.open(name));
        return _instance!;
      } on ArgumentError {
        continue;
      }
    }
    throw StateError('Unable to open host libzstd shared library.');
  }

  Uint8List compress(Uint8List data, {int level = 3}) {
    final srcLen = data.length;
    final srcPtr = calloc<Uint8>(srcLen == 0 ? 1 : srcLen);
    if (srcLen > 0) {
      srcPtr.asTypedList(srcLen).setAll(0, data);
    }

    final bound = _compressBound(srcLen);
    final dstPtr = calloc<Uint8>(bound == 0 ? 1 : bound);
    try {
      final result = _compress(
        dstPtr.cast(),
        bound,
        srcPtr.cast(),
        srcLen,
        level,
      );
      if (_isError(result) != 0) {
        final msg = _getErrorName(result).toDartString();
        throw FormatException('Zstd compression failed: $msg');
      }
      return Uint8List.fromList(dstPtr.asTypedList(result));
    } finally {
      calloc.free(srcPtr);
      calloc.free(dstPtr);
    }
  }

  Uint8List decompress(Uint8List compressed) {
    if (compressed.isEmpty) {
      throw const FormatException('Cannot decompress empty Zstd payload.');
    }
    final srcLen = compressed.length;
    final srcPtr = calloc<Uint8>(srcLen);
    srcPtr.asTypedList(srcLen).setAll(0, compressed);

    Pointer<Uint8>? dstPtr;
    try {
      final frameSize = _getFrameContentSize(srcPtr.cast(), srcLen);
      // ZSTD_CONTENTSIZE_UNKNOWN (-1) and ZSTD_CONTENTSIZE_ERROR (-2) map to negative 64-bit signed ints in Dart FFI.
      if (frameSize < 0 || frameSize > _maxDecompressedBytes) {
        throw const FormatException(
          'Invalid or unknown Zstd frame content size.',
        );
      }

      dstPtr = calloc<Uint8>(frameSize == 0 ? 1 : frameSize);
      final result = _decompress(
        dstPtr.cast(),
        frameSize,
        srcPtr.cast(),
        srcLen,
      );
      if (_isError(result) != 0) {
        final msg = _getErrorName(result).toDartString();
        throw FormatException('Zstd decompression failed: $msg');
      }
      return Uint8List.fromList(dstPtr.asTypedList(result));
    } finally {
      calloc.free(srcPtr);
      if (dstPtr != null) {
        calloc.free(dstPtr);
      }
    }
  }
}
