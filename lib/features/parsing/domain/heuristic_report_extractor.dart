import 'dart:math';

import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';
import 'package:vitarca/features/parsing/domain/report_extractor.dart';
import 'package:vitarca/features/parsing/domain/report_text_utils.dart';
import 'package:vitarca/features/parsing/domain/spatial_page_text_formatter.dart';

const scannedPagesIncompleteTextWarning =
    'One or more PDF pages appear scanned and may have incomplete text.';

class HeuristicReportExtractor implements ReportExtractor {
  const HeuristicReportExtractor(this._normalizer);

  final MetricNormalizer _normalizer;

  @override
  String get extractorId => 'heuristic_baseline';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final allPageLines = <({int pageNumber, String line})>[];
    for (final page in document.pages) {
      for (final line in _extractPageLines(page)) {
        allPageLines.add((pageNumber: page.pageNumber, line: line));
      }
    }

    if (allPageLines.isEmpty) {
      return const Failure(
        ParsingFailure('No readable text lines found in PDF document.'),
      );
    }

    final plainLines = allPageLines.map((e) => e.line).toList();
    final vendorName = _extractVendorName(plainLines, document.fileName);
    final reportDate = _extractReportDate(plainLines);
    final reportTitle = _extractReportTitle(plainLines, document.fileName);

    final observations = <ExtractedObservationDraft>[];
    for (final page in document.pages) {
      observations.addAll(
        extractPageObservations(page, indexOffset: observations.length),
      );
    }

    if (observations.isEmpty) {
      return Failure(
        ParsingFailure(
          'Heuristic extractor found zero lab results in ${document.fileName}.',
        ),
      );
    }

    final avgConfidence =
        observations.fold<double>(0, (sum, o) => sum + o.confidence) /
        observations.length;

    return Success(
      ParsedReportDraft(
        reportTitle: reportTitle,
        vendorName: vendorName,
        reportDate: reportDate,
        observations: observations,
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: [
          if (document.hasScannedPages) scannedPagesIncompleteTextWarning,
        ],
      ),
    );
  }

  List<ExtractedObservationDraft> extractPageObservations(
    IngestedPdfPage page, {
    int indexOffset = 0,
  }) {
    final observations = <ExtractedObservationDraft>[];
    final lines = _extractPageLines(page);
    var methodBeforeValue = false;
    for (var i = 0; i < lines.length; i++) {
      if (_isTableHeader(lines[i])) {
        methodBeforeValue = _methodBeforeValueOf(lines[i]) ?? methodBeforeValue;
      }
      final parsed = _parseLine(
        lines[i],
        pageNumber: page.pageNumber,
        index: indexOffset + observations.length + 1,
        methodBeforeValue: methodBeforeValue,
      );
      if (parsed == null) continue;
      if (parsed.refLow != null ||
          parsed.refHigh != null ||
          parsed.rawReferenceText != null) {
        observations.add(parsed);
        continue;
      }
      final below = ReportTextUtils.rangeBelowRow(lines, i);
      i += below?.consumed ?? 0;
      observations.add(
        below?.text == null
            ? parsed
            : parsed.copyWith(
                refLow: below!.low,
                refHigh: below.high,
                rawReferenceText: below.text,
                confidence: min(
                  0.95,
                  double.parse((parsed.confidence + 0.10).toStringAsFixed(2)),
                ),
              ),
      );
    }
    return observations;
  }

  List<String> _extractPageLines(IngestedPdfPage page) =>
      SpatialPageTextFormatter.formatPageLines(page);

  /// Whether a table header such as "TEST NAME   TECHNOLOGY   VALUE   UNITS"
  /// prints a method column between the test name and the value, or null for
  /// a header line with no value column, such as "Bio. Ref. Interval. :".
  bool? _methodBeforeValueOf(String header) {
    final cells = header
        .trim()
        .split(RegExp(r'\s{2,}|\||\t'))
        .map(
          (c) => c
              .toLowerCase()
              .split(RegExp(r'[^a-z]+'))
              .where((w) => w.isNotEmpty)
              .toSet(),
        )
        .toList();
    final methodColumn = cells.indexWhere(
      (words) => words.intersection(_methodHeaderWords).isNotEmpty,
    );
    final valueColumn = cells.indexWhere(
      (words) => words.intersection(_valueHeaderWords).isNotEmpty,
    );
    if (valueColumn < 0) return null;
    return methodColumn > 0 && valueColumn > methodColumn;
  }

  static const _methodHeaderWords = {'method', 'methodology', 'technology'};
  static const _valueHeaderWords = {'value', 'result', 'results', 'observed'};

  ExtractedObservationDraft? _parseLine(
    String rawLine, {
    required int pageNumber,
    required int index,
    bool methodBeforeValue = false,
  }) {
    final line = rawLine.trim();
    if (ReportTextUtils.isIgnoredNonDataLine(line) ||
        ReportTextUtils.isTableHeaderLine(line)) {
      return null;
    }

    if (line.contains('|')) {
      return _parseDelimitedColumns(
        line.split('|'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
      );
    }

    if (line.contains('\t')) {
      return _parseDelimitedColumns(
        line.split('\t'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
      );
    }

    final multiSpaceColumns = line.split(RegExp(r'\s{2,}'));
    if (multiSpaceColumns.length >= 2) {
      final parsed = _parseDelimitedColumns(
        multiSpaceColumns,
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
        methodBeforeValue: methodBeforeValue,
      );
      if (parsed != null) return parsed;
    }

    final colonIndex = line.indexOf(':');
    if (colonIndex > 0) {
      final beforeColon = line.substring(0, colonIndex).trim();
      final afterColon = line.substring(colonIndex + 1).trim();
      if (_isValidLabel(beforeColon) && afterColon.isNotEmpty) {
        return _parseKeyValuePair(
          label: beforeColon,
          valuePart: afterColon,
          rawLine: line,
          pageNumber: pageNumber,
          index: index,
        );
      }
    }

    return _parseSingleSpacedRow(line, pageNumber: pageNumber, index: index);
  }

  ExtractedObservationDraft? _parseDelimitedColumns(
    List<String> rawCells, {
    required String rawLine,
    required int pageNumber,
    required int index,
    bool methodBeforeValue = false,
  }) {
    final cells = rawCells
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    if (cells.length < 2) return null;

    final label = cells.first;
    if (!_isValidLabel(label)) return null;

    var rest = cells.sublist(1);
    if (methodBeforeValue && rest.length >= 2 && !_isValueCell(rest.first)) {
      rest = rest.sublist(1);
    }
    String? printedFlag = ReportTextUtils.attachedFlagOf(rest.first);
    final valueToken = _stripAbnormalFlag(rest.first);
    if (valueToken.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? inlineUnit;

    final isCountRange = ReportTextUtils.isCountRange(valueToken);
    final numMatch = isCountRange
        ? null
        : ReportTextUtils.numberPrefixRegex.firstMatch(valueToken);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty && !_looksLikeRange(trailing)) {
        if (!_looksLikeUnit(trailing)) return null;
        inlineUnit = trailing;
      }
    } else if (isCountRange) {
      textValue = valueToken;
    } else if (ReportTextUtils.isStatusText(valueToken)) {
      textValue = _normalizeQualitative(valueToken);
    } else {
      return null;
    }

    String? unit = inlineUnit;
    double? refLow;
    double? refHigh;
    String? rawRangeText;

    for (var i = 1; i < rest.length; i++) {
      if (ReportTextUtils.isAbnormalFlagCell(rest[i])) {
        printedFlag ??= rest[i].trim().toUpperCase();
        continue;
      }
      final cell = _stripAbnormalFlag(rest[i]);
      if (cell.isEmpty) continue;
      final parsedRange = _parseReferenceRange(cell);
      if (parsedRange != null) {
        refLow ??= parsedRange.low;
        refHigh ??= parsedRange.high;
        rawRangeText ??= cell;
        continue;
      }
      if (unit == null &&
          !ReportTextUtils.isStatusText(cell) &&
          !ReportTextUtils.flagTokenRegex.hasMatch(cell) &&
          _looksLikeUnit(cell)) {
        unit = cell;
      } else if (rawRangeText == null && ReportTextUtils.isStatusText(cell)) {
        rawRangeText = cell;
      }
    }
    if (isCountRange && unit != null) {
      textValue = '$textValue $unit';
      unit = null;
    }
    if (isCountRange &&
        ReportTextUtils.isUnitlessCountRange(textValue!, null)) {
      return null;
    }

    if (unit == null &&
        numMatch != null &&
        (numMatch.group(2) ?? '').isNotEmpty) {
      final candidate = _stripAbnormalFlag(numMatch.group(2)!);
      final embeddedRange = _parseReferenceRange(candidate);
      if (embeddedRange != null) {
        refLow ??= embeddedRange.low;
        refHigh ??= embeddedRange.high;
        rawRangeText ??= candidate;
      }
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRangeText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      printedFlag: printedFlag,
    );
  }

  ExtractedObservationDraft? _parseKeyValuePair({
    required String label,
    required String valuePart,
    required String rawLine,
    required int pageNumber,
    required int index,
  }) {
    final extractedRange = ReportTextUtils.extractTrailingBracketedRange(
      valuePart,
    );
    var working = extractedRange.remaining;
    final refLow = extractedRange.refLow;
    final refHigh = extractedRange.refHigh;
    final rawRangeText = extractedRange.rawReferenceText;

    final printedFlag = ReportTextUtils.attachedFlagOf(working);
    working = _stripAbnormalFlag(working);
    if (working.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? unit;

    final isCountRange = ReportTextUtils.isCountRange(working);
    final numMatch = isCountRange
        ? null
        : ReportTextUtils.numberPrefixRegex.firstMatch(working);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty) {
        if (!_looksLikeUnit(trailing)) return null;
        unit = trailing;
      }
    } else if (isCountRange) {
      if (ReportTextUtils.isUnitlessCountRange(working, null)) return null;
      textValue = working;
    } else if (ReportTextUtils.isStatusText(working)) {
      textValue = _normalizeQualitative(working);
    } else {
      return null;
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRangeText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      printedFlag: printedFlag,
    );
  }

  ExtractedObservationDraft? _parseSingleSpacedRow(
    String line, {
    required int pageNumber,
    required int index,
  }) {
    final match = RegExp(
      r'^([A-Za-z][A-Za-z0-9\s\-/().]{1,45}?)\s+([+-]?\d+(?:\.\d+)?)\s*(?:H|L|HIGH|LOW|\*)?\s+([^\s]+)(?:\s+(.*))?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (match == null) return null;

    final label = match.group(1)!.trim();
    if (!_isValidLabel(label)) return null;
    final value = double.tryParse(match.group(2)!);
    final rawUnit = match.group(3)!.trim();
    if (value == null || !_looksLikeUnit(rawUnit)) return null;

    final tail = (match.group(4) ?? '').trim();
    if (ReportTextUtils.continuesBand(tail)) return null;
    final parsedRange = tail.isNotEmpty ? _parseReferenceRange(tail) : null;

    return _buildObservation(
      index: index,
      label: label,
      numericValue: value,
      rawUnit: rawUnit,
      refLow: parsedRange?.low,
      refHigh: parsedRange?.high,
      rawReferenceText: parsedRange != null ? tail : null,
      pageNumber: pageNumber,
      sourceSnippet: line,
    );
  }

  ExtractedObservationDraft _buildObservation({
    required int index,
    required String label,
    required int pageNumber,
    required String sourceSnippet,
    double? numericValue,
    String? textValue,
    String? rawUnit,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
    String? printedFlag,
  }) {
    final normalizedMetric = _normalizer.resolveMetric(label);
    final normalizedUnit = rawUnit != null && rawUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(rawUnit)
        : null;

    var confidence = 0.60;
    if (normalizedMetric != null) confidence += 0.15;
    if (normalizedUnit != null || textValue != null) confidence += 0.10;
    if (refLow != null || refHigh != null) confidence += 0.10;
    confidence = min(0.95, double.parse(confidence.toStringAsFixed(2)));

    return ExtractedObservationDraft(
      id: 'draft-obs-$pageNumber-$index',
      rawLabel: label,
      canonicalCode: normalizedMetric?.loincCode,
      canonicalName: normalizedMetric?.canonicalName,
      numericValue: numericValue,
      textValue: textValue,
      unit: normalizedUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawReferenceText,
      confidence: confidence,
      sourcePage: pageNumber,
      sourceSnippet: sourceSnippet,
      printedFlag: printedFlag,
    );
  }

  ({double? low, double? high})? _parseReferenceRange(String raw) =>
      ReportTextUtils.parseReferenceRange(raw);

  bool _looksLikeRange(String text) => _parseReferenceRange(text) != null;

  bool _isValueCell(String cell) {
    final value = _stripAbnormalFlag(cell);
    return ReportTextUtils.numberPrefixRegex.hasMatch(value) ||
        ReportTextUtils.isCountRange(value) ||
        ReportTextUtils.isStatusText(value);
  }

  bool _looksLikeUnit(String text) => ReportTextUtils.looksLikeUnit(text);

  String _stripAbnormalFlag(String raw) =>
      ReportTextUtils.stripAbnormalFlag(raw);

  String _normalizeQualitative(String raw) =>
      ReportTextUtils.normalizeQualitative(raw);

  bool _isTableHeader(String line) => ReportTextUtils.isTableHeaderLine(line);

  bool _isValidLabel(String label) => ReportTextUtils.isValidLabel(label);

  String _extractVendorName(List<String> lines, String fileName) {
    final vendorHint = RegExp(
      r'\b(lab|labs|laboratory|diagnostics|diagnostic|clinic|hospital|'
      r'medical|pathology|health|quest|labcorp|synlab)\b',
      caseSensitive: false,
    );
    for (final line in lines.take(8)) {
      if (ReportTextUtils.metadataKeyRegex.hasMatch(line)) continue;
      if (vendorHint.hasMatch(line)) {
        return line
            .replaceFirst(
              RegExp(
                r'\s+(laboratory\s+report|lab\s+report)$',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
      }
    }
    for (final line in lines.take(4)) {
      if (!ReportTextUtils.metadataKeyRegex.hasMatch(line) &&
          !_isTableHeader(line) &&
          line.length >= 3 &&
          line.length <= 60) {
        return line;
      }
    }
    return ReportTextUtils.stemFromFileName(fileName);
  }

  String _extractReportTitle(List<String> lines, String fileName) =>
      ReportTextUtils.extractReportTitle(lines, fileName);

  DateTime? _extractReportDate(List<String> lines) =>
      ReportTextUtils.extractReportDate(lines);
}
