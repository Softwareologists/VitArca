import 'package:phr/core/utils/result.dart';

abstract class QrScannerPort {
  Future<Result<bool>> isCameraAvailable();

  Stream<String> scanFrames();

  Future<void> stopScanning();
}
