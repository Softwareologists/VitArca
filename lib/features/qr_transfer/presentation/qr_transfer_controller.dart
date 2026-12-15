import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/features/backup/domain/fhir_bundle_service.dart';
import 'package:open_health/features/qr_transfer/domain/qr_scanner_port.dart';
import 'package:open_health/features/qr_transfer/domain/qr_transfer_codec.dart';

final qrFhirBundleServicePortProvider = Provider<FhirBundleService>(
  (ref) => throw UnimplementedError(
    'qrFhirBundleServicePortProvider must be overridden with a FhirBundleService.',
  ),
);

final qrTransferCodecPortProvider = Provider<QrTransferCodec>(
  (ref) => throw UnimplementedError(
    'qrTransferCodecPortProvider must be overridden with a QrTransferCodec.',
  ),
);

final qrScannerPortProvider = Provider<QrScannerPort?>((ref) => null);
