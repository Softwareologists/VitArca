import 'dart:math';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';

class HeuristicReportExtractor implements ReportExtractor {
  const HeuristicReportExtractor(this._normalizer);

  final MetricNormalizer _normalizer;

  static final RegExp _separatorOnlyRegex = RegExp(r'^[\s\-_=*~.|]+$');
  static final RegExp _pageFooterRegex = RegExp(
    r'^page\s+\d+(\s+of\s+\d+)?$',
    caseSensitive: false,
  );
  static final RegExp _metadataKeyRegex = RegExp(
    r'^(patient(\s+name)?|name|dob|date\s+of\s+birth|age|sex|gender|mrn|'
    r'order(\s+id)?|report(\s+id)?|accession|specimen|sample(\s+id)?|'
    r'collected|collection\s+date|reported|report\s+date|date|doctor|'
    r'physician|referred\s+by|clinic|hospital|address|phone|tel|fax|'
    r'email|comment|comments|note|notes|interpretation|status|id)\s*:',
    caseSensitive: false,
  );
  static final Set<String> _headerTokens = {
    'test',
    'tests',
    'analyte',
    'parameter',
    'investigation',
    'result',
    'results',
    'value',
    'unit',
    'units',
    'reference',
    'ref',
    'range',
    'normal',
    'flag',
    'status',
    'method',
  };
  static final RegExp _flagTokenRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _qualitativeRegex = RegExp(
    r'^(negative|positive|non-reactive|non\s+reactive|reactive|trace|'
    r'normal|abnormal|not\s+detected|detected|absent|present)$',
    caseSensitive: false,
  );
  static final RegExp _numberPrefixRegex = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)(?:\s+(.*))?$',
  );
  static final RegExp _rangeBetweenRegex = RegExp(
    r'(-?\d+(?:\.\d+)?)\s*(?:-|–|—|\bto\b)\s*(-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _rangeUpperRegex = RegExp(
    r'^(?:ref(?:erence)?\s*:?\s*)?(?:<=|<|up\s+to|below)\s*(-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _rangeLowerRegex = RegExp(
    r'^(?:ref(?:erence)?\s*:?\s*)?(?:>=|>|above)\s*(-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );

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
    var obsCounter = 0;
    for (final entry in allPageLines) {
      final parsed = _parseLine(
        entry.line,
        pageNumber: entry.pageNumber,
        index: obsCounter + 1,
      );
      if (parsed != null) {
        obsCounter++;
        observations.add(parsed);
      }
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
          if (document.hasScannedPages) 'One or more PDF pages appear scanned and may have incomplete text.',
        ],
      ),
    );
  }

  List<String> _extractPageLines(IngestedPdfPage page) {
    final text = page.fullText.trim();
    if (text.isNotEmpty) {
      return text
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
    }
    if (page.blocks.isEmpty) return const [];

    final sorted = [...page.blocks]
      ..sort((a, b) {
        final topDiff = (a.top - b.top).abs();
        if (topDiff > 4.0) return a.top.compareTo(b.top);
        return a.left.compareTo(b.left);
      });

    final lines = <String>[];
    var currentTop = sorted.first.top;
    var parts = <String>[];
    for (final block in sorted) {
      if ((block.top - currentTop).abs() > 4.0) {
        lines.add(parts.join('   '));
        parts = [block.text.trim()];
        currentTop = block.top;
      } else {
        parts.add(block.text.trim());
      }
    }
    if (parts.isNotEmpty) {
      lines.add(parts.join('   '));
    }
    return lines;
  }

  ExtractedObservationDraft? _parseLine(
    String rawLine, {
    required int pageNumber,
    required int index,
  }) {
    final line = rawLine.trim();
    if (line.isEmpty ||
        _separatorOnlyRegex.hasMatch(line) ||
        _pageFooterRegex.hasMatch(line) ||
        _metadataKeyRegex.hasMatch(line) ||
        _isTableHeader(line)) {
      return null;
    }

    if (line.contains('|')) {
      return _parseDelimitedColumns(
        line.split('|'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
      );
    }

    if (line.contains('\t')) {
      return _parseDelimitedColumns(
        line.split('\t'),
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
      );
    }

    final multiSpaceColumns = line.split(RegExp(r'\s{2,}'));
    if (multiSpaceColumns.length >= 2) {
      final parsed = _parseDelimitedColumns(
        multiSpaceColumns,
        rawLine: line,
        pageNumber: pageNumber,
        index: index,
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
  }) {
    final cells = rawCells
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    if (cells.length < 2) return null;

    final label = cells.first;
    if (!_isValidLabel(label)) return null;

    final rest = cells.sublist(1);
    final valueToken = _stripAbnormalFlag(rest.first);
    if (valueToken.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? inlineUnit;

    final numMatch = _numberPrefixRegex.firstMatch(valueToken);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty && !_looksLikeRange(trailing)) {
        inlineUnit = trailing;
      }
    } else if (_qualitativeRegex.hasMatch(valueToken)) {
      textValue = _normalizeQualitative(valueToken);
    } else {
      return null;
    }

    String? unit = inlineUnit;
    double? refLow;
    double? refHigh;
    String? rawRangeText;

    for (var i = 1; i < rest.length; i++) {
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
          !_qualitativeRegex.hasMatch(cell) &&
          !_flagTokenRegex.hasMatch(cell) &&
          _looksLikeUnit(cell)) {
        unit = cell;
      } else if (rawRangeText == null && _qualitativeRegex.hasMatch(cell)) {
        rawRangeText = cell;
      }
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
    );
  }

  ExtractedObservationDraft? _parseKeyValuePair({
    required String label,
    required String valuePart,
    required String rawLine,
    required int pageNumber,
    required int index,
  }) {
    var working = valuePart.trim();
    double? refLow;
    double? refHigh;
    String? rawRangeText;

    final bracketRange = RegExp(r'[\(\[]([^\)\]]+)[\)\]]\s*$')
        .firstMatch(working);
    if (bracketRange != null) {
      final inner = bracketRange.group(1)!.trim();
      final cleanedInner = inner
          .replaceFirst(
            RegExp(
              r'^ref(?:erence)?(?:\s+range)?\s*:?\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final parsedRange = _parseReferenceRange(cleanedInner);
      if (parsedRange != null) {
        refLow = parsedRange.low;
        refHigh = parsedRange.high;
        rawRangeText = inner;
        working = working.substring(0, bracketRange.start).trim();
      }
    }

    working = _stripAbnormalFlag(working);
    if (working.isEmpty) return null;

    double? numericValue;
    String? textValue;
    String? unit;

    final numMatch = _numberPrefixRegex.firstMatch(working);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = _stripAbnormalFlag((numMatch.group(2) ?? '').trim());
      if (trailing.isNotEmpty && _looksLikeUnit(trailing)) {
        unit = trailing;
      }
    } else if (_qualitativeRegex.hasMatch(working)) {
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
    );
  }

  ({double? low, double? high})? _parseReferenceRange(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    final upper = _rangeUpperRegex.firstMatch(cleaned);
    if (upper != null) {
      return (low: null, high: double.tryParse(upper.group(1)!));
    }

    final lower = _rangeLowerRegex.firstMatch(cleaned);
    if (lower != null) {
      return (low: double.tryParse(lower.group(1)!), high: null);
    }

    final between = _rangeBetweenRegex.firstMatch(cleaned);
    if (between != null) {
      final low = double.tryParse(between.group(1)!);
      final high = double.tryParse(between.group(2)!);
      if (low != null && high != null && low <= high) {
        return (low: low, high: high);
      }
    }
    return null;
  }

  bool _looksLikeRange(String text) => _parseReferenceRange(text) != null;

  bool _looksLikeUnit(String text) {
    if (text.length > 20 || _flagTokenRegex.hasMatch(text)) return false;
    return RegExp(
          r'^(%|mg/dL|mmol/L|mmol/mol|g/dL|g/L|ng/dL|ng/mL|pg/mL|'
          r'uIU/mL|mIU/L|µIU/mL|U/L|IU/L|umol/L|µmol/L|pmol/L|10\*3/uL|'
          r'10\^3/uL|10\*9/L|10\^9/L|K/uL|/uL|mL/min/1\.73m2|mm\[?Hg\]?|'
          r'bpm|/min|kg|lbs?|steps|fl|fL|pg|mEq/L|sec|s)$',
          caseSensitive: false,
        ).hasMatch(text.replaceAll(' ', '')) ||
        text.contains('/') ||
        text == '%';
  }

  String _stripAbnormalFlag(String raw) {
    var result = raw.trim();
    result = result.replaceFirst(
      RegExp(
        r'\s+(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
        caseSensitive: false,
      ),
      '',
    );
    result = result.replaceFirst(
      RegExp(r'^(?:H|L|HH|LL|HIGH|LOW)\s+', caseSensitive: false),
      '',
    );
    return result.trim();
  }

  String _normalizeQualitative(String raw) {
    return raw.trim().replaceAllMapped(RegExp(r'[A-Za-z]+'), (m) {
      final word = m.group(0)!;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    });
  }

  bool _isTableHeader(String line) {
    final words = line
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    var hits = 0;
    for (final w in words) {
      if (_headerTokens.contains(w)) hits++;
    }
    return hits >= 2;
  }

  bool _isValidLabel(String label) {
    if (label.length < 2 || label.length > 80) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(label)) return false;
    if (_metadataKeyRegex.hasMatch('$label:')) return false;
    if (RegExp(r'^\d{1,2}[:/\-]\d{1,2}').hasMatch(label)) return false;
    return true;
  }

  String _extractVendorName(List<String> lines, String fileName) {
    final vendorHint = RegExp(
      r'\b(lab|labs|laboratory|diagnostics|diagnostic|clinic|hospital|'
      r'medical|pathology|health|quest|labcorp|synlab)\b',
      caseSensitive: false,
    );
    for (final line in lines.take(8)) {
      if (_metadataKeyRegex.hasMatch(line)) continue;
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
      if (!_metadataKeyRegex.hasMatch(line) &&
          !_isTableHeader(line) &&
          line.length >= 3 &&
          line.length <= 60) {
        return line;
      }
    }
    return _stemFromFileName(fileName);
  }

  String _extractReportTitle(List<String> lines, String fileName) {
    final panelHint = RegExp(
      r'\b(panel|profile|complete blood count|cbc|lipid|metabolic|thyroid|'
      r'liver function|kidney|urinalysis|report)\b',
      caseSensitive: false,
    );
    for (final line in lines.take(12)) {
      if (_metadataKeyRegex.hasMatch(line) || _isTableHeader(line)) continue;
      if (panelHint.hasMatch(line) && line.length <= 70) {
        return line;
      }
    }
    return _stemFromFileName(fileName);
  }

  DateTime? _extractReportDate(List<String> lines) {
    final prioritized = <String>[];
    final fallback = <String>[];
    final dateHint = RegExp(
      r'\b(date|reported|collected|sample|issued)\b',
      caseSensitive: false,
    );

    for (final line in lines.take(25)) {
      if (dateHint.hasMatch(line)) {
        prioritized.add(line);
      } else {
        fallback.add(line);
      }
    }

    for (final line in [...prioritized, ...fallback]) {
      final parsed = _parseDateFromText(line);
      if (parsed != null) return parsed;
    }
    return null;
  }

  DateTime? _parseDateFromText(String text) {
    final iso = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b').firstMatch(text);
    if (iso != null) {
      return _safeUtcDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }

    final slash = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{4})\b')
        .firstMatch(text);
    if (slash != null) {
      final a = int.parse(slash.group(1)!);
      final b = int.parse(slash.group(2)!);
      final year = int.parse(slash.group(3)!);
      if (a > 12) return _safeUtcDate(year, b, a);
      return _safeUtcDate(year, a, b);
    }

    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };

    final dmy = RegExp(r'\b(\d{1,2})[\s\-]([A-Za-z]{3})[a-z]*[\s,\-]+(\d{4})\b')
        .firstMatch(text);
    if (dmy != null) {
      final month = months[dmy.group(2)!.toLowerCase()];
      if (month != null) {
        return _safeUtcDate(
          int.parse(dmy.group(3)!),
          month,
          int.parse(dmy.group(1)!),
        );
      }
    }

    final mdy = RegExp(r'\b([A-Za-z]{3})[a-z]*\s+(\d{1,2}),?\s+(\d{4})\b')
        .firstMatch(text);
    if (mdy != null) {
      final month = months[mdy.group(1)!.toLowerCase()];
      if (month != null) {
        return _safeUtcDate(
          int.parse(mdy.group(3)!),
          month,
          int.parse(mdy.group(2)!),
        );
      }
    }

    return null;
  }

  DateTime? _safeUtcDate(int year, int month, int day) {
    if (year < 1900 ||
        year > 2100 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return null;
    }
    return DateTime.utc(year, month, day);
  }

  String _stemFromFileName(String fileName) {
    final trimmed = fileName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final spaced = trimmed.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    return spaced.isEmpty ? 'Lab Report' : spaced;
  }
}
