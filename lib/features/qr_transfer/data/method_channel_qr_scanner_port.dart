import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/qr_transfer/domain/qr_scanner_port.dart';

class MethodChannelQrScannerPort implements QrScannerPort {
  MethodChannelQrScannerPort({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('tech.softwareologists.vitarca/qr_scanner'),
       _eventChannel =
           eventChannel ??
           const EventChannel(
             'tech.softwareologists.vitarca/qr_scanner/frames',
           );

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  @override
  Future<Result<bool>> isCameraAvailable() async {
    try {
      final available = await _methodChannel.invokeMethod<bool>(
        'isCameraAvailable',
      );
      return Success(available ?? false);
    } on MissingPluginException {
      return const Success(false);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Camera QR scanner check failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Stream<String> scanFrames() {
    return _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is String && event.isNotEmpty)
        .cast<String>();
  }

  @override
  Future<void> stopScanning() async {
    try {
      await _methodChannel.invokeMethod<void>('stopScanning');
    } on MissingPluginException {
      // No native scanner registered on desktop/headless runs.
    }
  }
}
