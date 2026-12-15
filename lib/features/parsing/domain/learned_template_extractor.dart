import 'dart:math';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/layout_fingerprinter.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

class LearnedTemplateExtractor implements PartialPageExtractor {
  const LearnedTemplateExtractor({
    required this.fingerprinter,
    required this.repository,
    required this.normalizer,
  });

  final LayoutFingerprinter fingerprinter;
  final LayoutTemplateRepository repository;
  final MetricNormalizer normalizer;

  static final RegExp _qualitativeRegex = RegExp(
    r'^(negative|positive|non-reactive|non\s+reactive|reactive|trace|'
    r'normal|abnormal|not\s+detected|detected|absent|present)$',
    caseSensitive: false,
  );
  static final RegExp _flagTokenRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _numberWithOptionalUnitRegex = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)(?:\s+([A-Za-z%/\^\*\d.\[\]]+))?$',
  );
  static final RegExp _rangeLikeRegex = RegExp(
    r'(?:-?\d+(?:\.\d+)?\s*(?:-|–|—|\bto\b)\s*-?\d+(?:\.\d+)?)|'
    r'(?:^(?:<=|<|>=|>|≤|≥)\s*-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );

  @override
  String get extractorId => 'learned_template';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    final partialResult = await extractPartial(document);
    if (partialResult is Failure<PartialExtractionResult>) {
      return Failure(partialResult.error);
    }

    final partial = (partialResult as Success<PartialExtractionResult>).value;
    final matchedDraft = partial.matchedDraft;
    if (matchedDraft == null || matchedDraft.observations.isEmpty) {
      return Failure(
        ParsingFailure(
          partial.warnings.isNotEmpty
              ? partial.warnings.join(' | ')
              : 'No learned layout template matched ${document.fileName}.',
        ),
      );
    }

    if (partial.remainingPageNumbers.isNotEmpty) {
      return Failure(
        ParsingFailure(
          'Template matched partial document; pages '
          '${partial.remainingPageNumbers.join(', ')} require fallback extraction.',
        ),
      );
    }

    return Success(matchedDraft);
  }

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final pageFingerprints = fingerprinter.fingerprintPages(document);
    String? vendorSignature;
    for (final fp in pageFingerprints.values) {
      if (fp != null) {
        vendorSignature = fp.vendorSignature;
        break;
      }
    }

    final nonBlankPages = <int>[];
    for (final page in document.pages) {
      if (SpatialPageTextFormatter.formatPageLines(page).isNotEmpty) {
        nonBlankPages.add(page.pageNumber);
      }
    }

    if (vendorSignature == null) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: nonBlankPages,
        ),
      );
    }

    final vendorResult = await repository.findByVendorSignature(
      vendorSignature,
    );
    if (vendorResult is Failure<VendorLayoutTemplates?>) {
      return Failure(vendorResult.error);
    }
    final vendorTemplates =
        (vendorResult as Success<VendorLayoutTemplates?>).value;
    if (vendorTemplates == null) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: nonBlankPages,
        ),
      );
    }

    final matchedObservations = <ExtractedObservationDraft>[];
    final remainingPageNumbers = <int>[];
    final warnings = <String>[];
    final firstPageTopLines = <String>[];
    final matchedPageTopLines = <String>[];

    for (final page in document.pages) {
      final lines = SpatialPageTextFormatter.formatPageLines(page);
      if (page.pageNumber == 1) {
        firstPageTopLines.addAll(lines.take(25));
      }
      if (lines.isEmpty) continue;

      final fp = pageFingerprints[page.pageNumber];
      if (fp == null) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      final pageTemplate = vendorTemplates.findPageTemplate(fp.layoutHash);
      if (pageTemplate == null) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      if (pageTemplate.delimiter != fp.delimiter ||
          (pageTemplate.delimiter != TemplateDelimiter.colonKeyValue &&
              pageTemplate.expectedColumnCount != fp.columnCount) ||
          !_listsEqual(pageTemplate.headerColumns, fp.headerColumns)) {
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      final pageObservations = <ExtractedObservationDraft>[];
      var pageCandidateRows = 0;

      var startIndex = 0;
      if (pageTemplate.headerColumns.isNotEmpty) {
        final headerIdx = lines.indexWhere(
          (ln) => LayoutFingerprinter.isTableHeaderLine(ln),
        );
        if (headerIdx >= 0) {
          startIndex = headerIdx + 1;
        }
      }

      for (var i = startIndex; i < lines.length; i++) {
        final line = lines[i].trim();
        if (LayoutFingerprinter.isIgnoredNonDataLine(line) ||
            LayoutFingerprinter.isTableHeaderLine(line)) {
          continue;
        }
        if (LayoutFingerprinter.normalizeLabel(line) == fp.vendorSignature) {
          continue;
        }

        if (pageTemplate.delimiter == TemplateDelimiter.colonKeyValue ||
            pageTemplate.columnMapping.isKeyValueFormat) {
          final colonIdx = line.indexOf(':');
          if (colonIdx <= 0) continue;
          pageCandidateRows++;
          final parsed = _parseKeyValueLine(
            line: line,
            pageNumber: page.pageNumber,
            index: matchedObservations.length + pageObservations.length + 1,
            pageTemplate: pageTemplate,
            labelRules: vendorTemplates.labelRules,
          );
          if (parsed != null) {
            pageObservations.add(parsed);
          }
          continue;
        }

        final cells = LayoutFingerprinter.splitRowCells(
          line,
          pageTemplate.delimiter,
        );
        if (cells.length < 2) continue;
        pageCandidateRows++;

        final parsed = _parseTabularCells(
          cells: cells,
          rawLine: line,
          pageNumber: page.pageNumber,
          index: matchedObservations.length + pageObservations.length + 1,
          pageTemplate: pageTemplate,
          labelRules: vendorTemplates.labelRules,
        );
        if (parsed != null) {
          pageObservations.add(parsed);
        }
      }

      final pageParsedRows = pageObservations.length;
      final matchRatio = pageCandidateRows == 0
          ? 1.0
          : pageParsedRows / pageCandidateRows;
      if (pageParsedRows == 0 ||
          (pageCandidateRows >= 2 && matchRatio < 0.60)) {
        warnings.add(
          'Page ${page.pageNumber}: structural drift detected '
          '($pageParsedRows/$pageCandidateRows rows matched template "${vendorTemplates.vendorName}").',
        );
        remainingPageNumbers.add(page.pageNumber);
        continue;
      }

      matchedObservations.addAll(pageObservations);
      if (matchedPageTopLines.isEmpty) {
        matchedPageTopLines.addAll(lines.take(25));
      }
    }

    if (matchedObservations.isEmpty) {
      return Success(
        PartialExtractionResult(
          matchedDraft: null,
          remainingPageNumbers: remainingPageNumbers,
          warnings: warnings,
        ),
      );
    }

    final topLines = firstPageTopLines.isNotEmpty
        ? firstPageTopLines
        : matchedPageTopLines;
    final reportDate = _extractReportDate(topLines);
    final reportTitle = _extractReportTitle(topLines, document.fileName);
    final avgConfidence =
        matchedObservations.fold<double>(0, (sum, o) => sum + o.confidence) /
        matchedObservations.length;

    return Success(
      PartialExtractionResult(
        matchedDraft: ParsedReportDraft(
          reportTitle: reportTitle,
          vendorName: vendorTemplates.vendorName,
          reportDate: reportDate,
          observations: matchedObservations,
          strategyUsed: ExtractionStrategy.learnedTemplate,
          overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
          warnings: warnings,
        ),
        remainingPageNumbers: remainingPageNumbers,
        warnings: warnings,
      ),
    );
  }

  ExtractedObservationDraft? _parseTabularCells({
    required List<String> cells,
    required String rawLine,
    required int pageNumber,
    required int index,
    required LearnedPageTemplate pageTemplate,
    required Map<String, LearnedLabelRule> labelRules,
  }) {
    final mapping = pageTemplate.columnMapping;
    if (mapping.labelColumn >= cells.length ||
        mapping.valueColumn >= cells.length ||
        cells.length > pageTemplate.expectedColumnCount + 1) {
      return null;
    }

    final label = cells[mapping.labelColumn].trim();
    if (!_isValidLabel(label)) return null;

    final rawValueCell = _stripFlag(cells[mapping.valueColumn]);
    if (rawValueCell.isEmpty || _rangeLikeRegex.hasMatch(rawValueCell)) {
      return null;
    }

    double? numericValue;
    String? textValue;
    String? inlineUnit;

    final numMatch = _numberWithOptionalUnitRegex.firstMatch(rawValueCell);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = (numMatch.group(2) ?? '').trim();
      if (trailing.isNotEmpty) {
        if ((mapping.valueIncludesUnit || mapping.unitColumn == null) &&
            _looksLikeUnit(trailing)) {
          inlineUnit = trailing;
        } else {
          return null;
        }
      }
    } else if (_qualitativeRegex.hasMatch(rawValueCell)) {
      textValue = _normalizeQualitative(rawValueCell);
    } else {
      return null;
    }

    if (numericValue == null && textValue == null) return null;

    String? rawUnit = inlineUnit;
    if (rawUnit == null &&
        mapping.unitColumn != null &&
        mapping.unitColumn! < cells.length) {
      final candidateUnit = _stripFlag(cells[mapping.unitColumn!]);
      if (candidateUnit.isNotEmpty &&
          candidateUnit != '-' &&
          candidateUnit.toUpperCase() != 'N/A' &&
          !_flagTokenRegex.hasMatch(candidateUnit)) {
        if (!_looksLikeUnit(candidateUnit)) return null;
        rawUnit = candidateUnit;
      }
    }

    double? refLow;
    double? refHigh;
    String? rawRefText;
    if (mapping.referenceColumn != null &&
        mapping.referenceColumn! < cells.length) {
      final candidateRef = cells[mapping.referenceColumn!].trim();
      if (candidateRef.isNotEmpty && candidateRef != '-') {
        final parsedRange = LlmExtractionJsonParser.parseReferenceRange(
          candidateRef,
        );
        if (parsedRange != null) {
          refLow = parsedRange.low;
          refHigh = parsedRange.high;
          rawRefText = candidateRef;
        } else if (_qualitativeRegex.hasMatch(candidateRef)) {
          rawRefText = candidateRef;
        }
      }
    }

    return _buildObservation(
      index: index,
      label: label,
      numericValue: numericValue,
      textValue: textValue,
      rawUnit: rawUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
      pageNumber: pageNumber,
      sourceSnippet: rawLine,
      labelRules: labelRules,
    );
  }

  ExtractedObservationDraft? _parseKeyValueLine({
    required String line,
    required int pageNumber,
    required int index,
    required LearnedPageTemplate pageTemplate,
    required Map<String, LearnedLabelRule> labelRules,
  }) {
    final colonIdx = line.indexOf(':');
    if (colonIdx <= 0) return null;

    final label = line.substring(0, colonIdx).trim();
    var working = line.substring(colonIdx + 1).trim();
    if (!_isValidLabel(label) || working.isEmpty) return null;

    double? refLow;
    double? refHigh;
    String? rawRefText;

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
      final parsedRange = LlmExtractionJsonParser.parseReferenceRange(
        cleanedInner,
      );
      if (parsedRange != null) {
        refLow = parsedRange.low;
        refHigh = parsedRange.high;
        rawRefText = inner;
        working = working.substring(0, bracketRange.start).trim();
      }
    }

    working = _stripFlag(working);
    if (working.isEmpty || _rangeLikeRegex.hasMatch(working)) return null;

    double? numericValue;
    String? textValue;
    String? rawUnit;

    final numMatch = _numberWithOptionalUnitRegex.firstMatch(working);
    if (numMatch != null) {
      numericValue = double.tryParse(numMatch.group(1)!);
      final trailing = (numMatch.group(2) ?? '').trim();
      if (trailing.isNotEmpty) {
        if (!_looksLikeUnit(trailing)) return null;
        rawUnit = trailing;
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
      rawUnit: rawUnit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
      pageNumber: pageNumber,
      sourceSnippet: line,
      labelRules: labelRules,
    );
  }

  ExtractedObservationDraft _buildObservation({
    required int index,
    required String label,
    required int pageNumber,
    required String sourceSnippet,
    required Map<String, LearnedLabelRule> labelRules,
    double? numericValue,
    String? textValue,
    String? rawUnit,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
  }) {
    final normLabel = LayoutFingerprinter.normalizeLabel(label);
    final rule = labelRules[normLabel];
    final resolved = normalizer.resolveMetric(label);

    final canonicalCode = rule?.canonicalCode ?? resolved?.loincCode;
    final canonicalName = rule?.canonicalName ?? resolved?.canonicalName;
    final normalizedUnit = rawUnit != null && rawUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(rawUnit)
        : rule?.defaultUnit;

    var confidence = 0.92;
    if (canonicalCode != null) confidence += 0.03;
    if (normalizedUnit != null || textValue != null) confidence += 0.02;
    confidence = min(0.97, double.parse(confidence.toStringAsFixed(2)));

    return ExtractedObservationDraft(
      id: 'tpl-obs-$pageNumber-$index',
      rawLabel: label,
      canonicalCode: canonicalCode,
      canonicalName: canonicalName,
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

  static bool _isValidLabel(String label) {
    if (label.length < 2 || label.length > 80) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(label)) return false;
    if (LayoutFingerprinter.isIgnoredNonDataLine('$label:')) return false;
    if (RegExp(r'^\d{1,2}[:/\-]\d{1,2}').hasMatch(label)) return false;
    if (_flagTokenRegex.hasMatch(label)) return false;
    return true;
  }

  static bool _looksLikeUnit(String text) {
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

  static String _stripFlag(String raw) {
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

  static String _normalizeQualitative(String raw) {
    return raw.trim().replaceAllMapped(RegExp(r'[A-Za-z]+'), (m) {
      final word = m.group(0)!;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    });
  }

  static bool _listsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _extractReportTitle(List<String> lines, String fileName) {
    final panelHint = RegExp(
      r'\b(panel|profile|complete blood count|cbc|lipid|metabolic|thyroid|'
      r'liver function|kidney|urinalysis|report)\b',
      caseSensitive: false,
    );
    for (final line in lines.take(12)) {
      if (LayoutFingerprinter.isIgnoredNonDataLine(line) ||
          LayoutFingerprinter.isTableHeaderLine(line)) {
        continue;
      }
      if (panelHint.hasMatch(line) && line.length <= 70) {
        return line;
      }
    }
    final trimmed = fileName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final spaced = trimmed.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    return spaced.isEmpty ? 'Lab Report' : spaced;
  }

  static DateTime? _extractReportDate(List<String> lines) {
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

  static DateTime? _parseDateFromText(String text) {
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

  static DateTime? _safeUtcDate(int year, int month, int day) {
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
}
