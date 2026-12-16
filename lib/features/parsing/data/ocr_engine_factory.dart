import 'package:vitarca/features/parsing/data/mlkit_ocr_engine.dart';
import 'package:vitarca/features/parsing/domain/ocr_engine.dart';

/// Builds the OCR engine for this build. The F-Droid build replaces this file
/// with `tool/fdroid/overlay/lib/features/parsing/data/ocr_engine_factory.dart`.
OcrEngine createOcrEngine() => MlKitOcrEngine();
