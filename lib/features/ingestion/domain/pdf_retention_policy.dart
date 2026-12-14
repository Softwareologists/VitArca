import 'package:open_health/core/utils/result.dart';

enum PdfRetentionMode {
  keepCompressed('keep_compressed'),
  discardAfterVerification('discard_after_verification');

  const PdfRetentionMode(this.wireValue);

  final String wireValue;

  static PdfRetentionMode fromWire(String value) {
    for (final mode in values) {
      if (mode.wireValue == value) return mode;
    }
    throw FormatException('Unsupported PDF retention mode: $value');
  }
}

abstract class PdfRetentionSettingsRepository {
  Future<Result<PdfRetentionMode>> getGlobalMode();

  Future<Result<void>> setGlobalMode(PdfRetentionMode mode);
}

class PdfRetentionResolver {
  static bool shouldRetain({
    required PdfRetentionMode globalMode,
    bool? perImportOverride,
  }) {
    if (perImportOverride != null) return perImportOverride;
    return globalMode == PdfRetentionMode.keepCompressed;
  }
}
