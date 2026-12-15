import 'dart:convert';
import 'dart:math';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

class LlmExtractionJsonParser {
  const LlmExtractionJsonParser(this._normalizer);

  final MetricNormalizer _normalizer;

  static const String extractionJsonSchema = '''
{
  "type": "object",
  "additionalProperties": false,
  "required": ["vendorName", "reportTitle", "observations"],
  "properties": {
    "vendorName": { "type": "string" },
    "reportTitle": { "type": "string" },
    "reportDate": { "type": ["string", "null"], "format": "date" },
    "observations": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["label"],
        "properties": {
          "label": { "type": "string" },
          "numericValue": { "type": ["number", "null"] },
          "textValue": { "type": ["string", "null"] },
          "unit": { "type": ["string", "null"] },
          "rawReferenceText": { "type": ["string", "null"] },
          "refLow": { "type": ["number", "null"] },
          "refHigh": { "type": ["number", "null"] },
          "sourcePage": { "type": "integer" },
          "confidence": { "type": "number" }
        }
      }
    }
  }
}
''';

  static const String systemPrompt =
      'You are a medical lab report parser. Extract all patient laboratory, '
      'diagnostic, and clinical observations from the supplied report text. '
      'Ignore clinical guideline cutoffs, interpretation paragraphs, and '
      'doctor or lab address metadata. Copy the exact printed reference interval '
      'text into rawReferenceText before deriving refLow and refHigh '
      '(for example, "3.4 - 10.8", "< 100", ">59"). '
      'Respond strictly with single-line compact JSON with no indentation or markdown matching: '
      '{"vendorName": string, "reportTitle": string, "reportDate": "YYYY-MM-DD"|null, '
      '"observations": [{"label": string, "numericValue": number|null, '
      '"textValue": string|null, "unit": string|null, "rawReferenceText": string|null, '
      '"refLow": number|null, "refHigh": number|null, "sourcePage": integer}]}. '
      'Never invent measurements or reference ranges.';

  static String extractPageText(IngestedPdfPage page) =>
      SpatialPageTextFormatter.formatPageText(page);

  static String buildPagePrompt(
    IngestedPdfDocument document,
    IngestedPdfPage page,
  ) {
    final buffer = StringBuffer()
      ..writeln('File: ${document.fileName}')
      ..writeln('--- PAGE ${page.pageNumber} ---')
      ..writeln(extractPageText(page));
    return buffer.toString().trim();
  }

  static String buildChunkPrompt(
    IngestedPdfDocument document,
    IngestedPdfPage page, {
    required String chunkText,
    required int chunkIndex,
    required int totalChunks,
  }) {
    final buffer = StringBuffer()
      ..writeln('File: ${document.fileName}')
      ..writeln(
        '--- PAGE ${page.pageNumber} CHUNK $chunkIndex/$totalChunks ---',
      )
      ..writeln(chunkText);
    return buffer.toString().trim();
  }

  static String buildUserPrompt(IngestedPdfDocument document) {
    final buffer = StringBuffer()..writeln('File: ${document.fileName}');
    for (final page in document.pages) {
      buffer
        ..writeln('--- PAGE ${page.pageNumber} ---')
        ..writeln(extractPageText(page));
    }
    return buffer.toString().trim();
  }

  static String defaultTitleFromFileName(String fileName) =>
      _stemFromFileName(fileName);

  Result<ParsedReportDraft> parseResponse({
    required String rawOutput,
    required ExtractionStrategy strategy,
    required String fallbackFileName,
    int defaultPage = 1,
    bool forceDefaultPage = false,
    int observationIdOffset = 0,
  }) {
    final jsonMap = _decodeJsonObject(rawOutput);
    if (jsonMap == null) {
      return const Failure(
        ParsingFailure('Model output did not contain a valid JSON object.'),
      );
    }

    final rawObservations = jsonMap['observations'];
    if (rawObservations is! List) {
      return const Failure(
        ParsingFailure('Model output JSON missing "observations" array.'),
      );
    }

    final warnings = <String>[];
    final observations = <ExtractedObservationDraft>[];

    for (var i = 0; i < rawObservations.length; i++) {
      final entry = rawObservations[i];
      if (entry is! Map<String, Object?>) {
        warnings.add('Skipped malformed observation entry at index $i.');
        continue;
      }

      final parsed = _parseObservationRow(
        entry,
        index: observationIdOffset + i + 1,
        defaultPage: defaultPage,
        forceDefaultPage: forceDefaultPage,
      );
      if (parsed == null) {
        warnings.add('Skipped incomplete observation entry at index $i.');
        continue;
      }
      observations.add(parsed);
    }

    if (observations.isEmpty) {
      return const Failure(
        ParsingFailure('Model output contained zero valid observations.'),
      );
    }

    final avgConfidence =
        observations.fold<double>(0, (sum, o) => sum + o.confidence) /
        observations.length;

    final rawVendor = _nonEmptyString(jsonMap['vendorName']);
    final rawTitle = _nonEmptyString(jsonMap['reportTitle']);
    final reportDate = _parseIsoDate(jsonMap['reportDate']);

    return Success(
      ParsedReportDraft(
        reportTitle: rawTitle ?? _stemFromFileName(fallbackFileName),
        vendorName: rawVendor ?? 'Unknown Lab',
        reportDate: reportDate,
        observations: observations,
        strategyUsed: strategy,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: warnings,
      ),
    );
  }

  ExtractedObservationDraft? _parseObservationRow(
    Map<String, Object?> row, {
    required int index,
    required int defaultPage,
    required bool forceDefaultPage,
  }) {
    final rawLabel =
        _nonEmptyString(row['label']) ?? _nonEmptyString(row['name']);
    if (rawLabel == null) return null;

    final numericValue =
        _parseNumber(row['numericValue'] ?? row['value']) ??
        (row['textValue'] is String ? _parseNumber(row['textValue']) : null);
    final textValue = numericValue == null
        ? _nonEmptyString(row['textValue'] ?? row['value'])
        : _nonEmptyString(row['textValue']);

    if (numericValue == null && textValue == null) return null;

    final rawUnit = _nonEmptyString(row['unit']);
    final normalizedUnit = rawUnit != null
        ? UnitNormalizer.canonicalize(rawUnit)
        : null;
    final rawRefText = _nonEmptyString(row['rawReferenceText']);
    var refLow = _parseNumber(row['refLow']);
    var refHigh = _parseNumber(row['refHigh']);
    if (refLow == null && refHigh == null && rawRefText != null) {
      final parsedRange = parseReferenceRange(rawRefText);
      if (parsedRange != null) {
        refLow = parsedRange.low;
        refHigh = parsedRange.high;
      }
    }

    final rawPage = row['sourcePage'];
    final sourcePage = forceDefaultPage
        ? defaultPage
        : (rawPage is int && rawPage >= 1 ? rawPage : defaultPage);

    final resolved = _normalizer.resolveMetric(rawLabel);

    final rawConfidence = _parseNumber(row['confidence']);
    final confidence = rawConfidence != null
        ? min(1.0, max(0.0, rawConfidence))
        : (resolved != null ? 0.88 : 0.78);

    return ExtractedObservationDraft(
      id: 'llm-obs-$sourcePage-$index',
      rawLabel: rawLabel,
      canonicalCode: resolved?.loincCode,
      canonicalName: resolved?.canonicalName,
      numericValue: numericValue,
      textValue: textValue,
      unit: normalizedUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
      confidence: confidence,
      sourcePage: sourcePage,
    );
  }

  Map<String, Object?>? _decodeJsonObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final direct = _tryJsonMap(trimmed);
    if (direct != null) return direct;

    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)\s*```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      final fenced = _tryJsonMap(fenceMatch.group(1)!);
      if (fenced != null) return fenced;
    }

    final firstBrace = trimmed.indexOf('{');
    final lastBrace = trimmed.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      final sliced = trimmed.substring(firstBrace, lastBrace + 1);
      final fromSlice = _tryJsonMap(sliced);
      if (fromSlice != null) return fromSlice;

      final withoutTrailingCommas = sliced.replaceAllMapped(
        RegExp(r',(\s*[}\]])'),
        (m) => m.group(1)!,
      );
      return _tryJsonMap(withoutTrailingCommas);
    }

    return null;
  }

  Map<String, Object?>? _tryJsonMap(String candidate) {
    try {
      final decoded = jsonDecode(candidate.trim());
      if (decoded is Map<String, Object?>) return decoded;
    } on FormatException {
      return null;
    }
    return null;
  }

  static ({double? low, double? high})? parseReferenceRange(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    final between = RegExp(
      r'(-?\d+(?:\.\d+)?)\s*(?:-|–|—|\bto\b)\s*(-?\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (between != null) {
      final low = double.tryParse(between.group(1)!);
      final high = double.tryParse(between.group(2)!);
      if (low != null && high != null && low <= high) {
        return (low: low, high: high);
      }
    }

    final upper = RegExp(r'(?:<=|<|≤)\s*(-?\d+(?:\.\d+)?)').firstMatch(cleaned);
    final lower = RegExp(r'(?:>=|>|≥)\s*(-?\d+(?:\.\d+)?)').firstMatch(cleaned);
    if (upper != null && lower == null) {
      return (low: null, high: double.tryParse(upper.group(1)!));
    }
    if (lower != null && upper == null) {
      return (low: double.tryParse(lower.group(1)!), high: null);
    }
    // Combined cutoffs like "≥5.0 <5.0" encode undesirable vs. desirable upper bound.
    if (upper != null && lower != null) {
      return (low: null, high: double.tryParse(upper.group(1)!));
    }
    return null;
  }

  double? _parseNumber(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      final stripped = trimmed.replaceFirst(RegExp(r'^[<>≤≥]=?\s*'), '');
      return double.tryParse(stripped);
    }
    return null;
  }

  String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  DateTime? _parseIsoDate(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final dateOnly = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$')
        .firstMatch(trimmed);
    if (dateOnly != null) {
      return DateTime.utc(
        int.parse(dateOnly.group(1)!),
        int.parse(dateOnly.group(2)!),
        int.parse(dateOnly.group(3)!),
      );
    }
    return DateTime.tryParse(trimmed)?.toUtc();
  }

  static String _stemFromFileName(String fileName) {
    final trimmed = fileName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final spaced = trimmed.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    return spaced.isEmpty ? 'Lab Report' : spaced;
  }
}
