import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vitarca/features/parsing/data/unavailable_ocr_engine.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';

/// Builds the OCR engine for the F-Droid build, which ships without ML Kit.
OcrEngine createOcrEngine() => const UnavailableOcrEngine();

/// The F-Droid build ships no OCR library, so it has no licences to add.
Stream<LicenseEntry> ocrEngineLicenses(AssetBundle bundle) =>
    const Stream.empty();
