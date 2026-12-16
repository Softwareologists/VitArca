import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vitarca/features/parsing/data/mlkit_ocr_engine.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';

/// Builds the OCR engine for this build. The F-Droid build replaces this file
/// with `tool/fdroid/overlay/lib/features/parsing/data/ocr_engine_factory.dart`.
OcrEngine createOcrEngine() => MlKitOcrEngine();

/// Yields the licences of ML Kit and of the libraries bundled with it, read
/// from `assets/licenses/mlkit.json.gz`, which `tool/licenses/collect.sh`
/// writes.
Stream<LicenseEntry> ocrEngineLicenses(AssetBundle bundle) async* {
  final data = await bundle.load('assets/licenses/mlkit.json.gz');
  final json = jsonDecode(
    utf8.decode(
      gzip.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ),
    ),
  ) as Map<String, dynamic>;
  const packages = ['Google ML Kit'];
  yield LicenseEntryWithLineBreaks(packages, json['notice'] as String);
  final libraries = json['libraries'] as Map<String, dynamic>;
  for (final MapEntry(:key, :value) in libraries.entries) {
    for (final text in (value as List<dynamic>).cast<String>()) {
      yield LicenseEntryWithLineBreaks(packages, '$key\n\n$text');
    }
  }
}
