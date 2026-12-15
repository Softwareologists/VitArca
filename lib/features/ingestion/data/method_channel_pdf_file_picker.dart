import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_file_picker.dart';

class MethodChannelPdfFilePicker implements PdfFilePicker {
  MethodChannelPdfFilePicker({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/pdf_picker');

  final MethodChannel _channel;

  @override
  Future<Result<PickedPdfFile?>> pickPdf() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('pickPdf');
      if (raw == null) {
        return const Success(null);
      }

      final rawBytes = raw['bytes'];
      if (rawBytes is! Uint8List) {
        return const Failure(
          PlatformFailure('Selected file did not return readable PDF bytes.'),
        );
      }

      final rawName = raw['fileName'];
      final fileName = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : 'report.pdf';

      return Success(PickedPdfFile(fileName: fileName, bytes: rawBytes));
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'PDF file picker is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to pick PDF file.',
          cause: error,
        ),
      );
    }
  }
}
