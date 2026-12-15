import 'dart:typed_data';

import 'package:vitarca/core/utils/result.dart';

abstract class PdfSharePort {
  Future<Result<String?>> savePdf({
    required String suggestedFileName,
    required Uint8List bytes,
  });

  Future<Result<bool>> sharePdf({
    required String fileName,
    required Uint8List bytes,
    String? subject,
  });
}
