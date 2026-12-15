import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

class PickedPdfFile extends Equatable {
  const PickedPdfFile({required this.fileName, required this.bytes});

  final String fileName;
  final Uint8List bytes;

  @override
  List<Object?> get props => [fileName, bytes];
}

abstract class PdfFilePicker {
  Future<Result<PickedPdfFile?>> pickPdf();
}
