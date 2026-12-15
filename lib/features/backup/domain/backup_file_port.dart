import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

class PickedBackupFile extends Equatable {
  const PickedBackupFile({required this.fileName, required this.bytes});

  final String fileName;
  final Uint8List bytes;

  @override
  List<Object?> get props => [fileName, bytes];
}

abstract class BackupFilePort {
  Future<Result<String?>> saveFile({
    required String suggestedFileName,
    required String mimeType,
    required Uint8List bytes,
  });

  Future<Result<PickedBackupFile?>> pickFile({
    required List<String> allowedExtensions,
  });
}
