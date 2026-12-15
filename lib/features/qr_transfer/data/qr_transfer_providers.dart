import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/storage/storage_providers.dart';
import 'package:open_health/features/qr_transfer/data/method_channel_qr_scanner_port.dart';
import 'package:open_health/features/qr_transfer/domain/qr_scanner_port.dart';
import 'package:open_health/features/qr_transfer/domain/qr_transfer_codec.dart';

final qrTransferCodecProvider = Provider<QrTransferCodec>(
  (ref) =>
      QrTransferCodec(compressionCodec: ref.watch(compressionCodecProvider)),
);

final qrScannerConcreteProvider = Provider<QrScannerPort>(
  (ref) => MethodChannelQrScannerPort(),
);
