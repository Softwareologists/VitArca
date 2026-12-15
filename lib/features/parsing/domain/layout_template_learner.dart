import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/normalization/metric_normalizer.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/layout_fingerprinter.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';
import 'package:open_health/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

class LayoutTemplateLearner {
  const LayoutTemplateLearner({
    required this.fingerprinter,
    required this.repository,
  });

  final LayoutFingerprinter fingerprinter;
  final LayoutTemplateRepository repository;

  static final RegExp _flagTokenRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _numberPrefixRegex = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)(?:\s+(.*))?$',
  );

  Future<Result<LearnedLayoutTemplate>> learnFromConfirmedDraft({
    required IngestedPdfDocument document,
    required ParsedReportDraft confirmedDraft,
  }) async {
    final result = await learnAllFromConfirmedDraft(
      document: document,
      confirmedDraft: confirmedDraft,
    );
    return result.when(
      success: (templates) => Success(templates.first),
      failure: Failure.new,
    );
  }

  Future<Result<List<LearnedLayoutTemplate>>> learnAllFromConfirmedDraft({
    required IngestedPdfDocument document,
    required ParsedReportDraft confirmedDraft,
  }) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ValidationFailure('Cannot learn layout template from empty PDF.'),
      );
    }
    if (confirmedDraft.observations.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Cannot learn layout template from draft with zero observations.',
        ),
      );
    }

    final pageFingerprints = fingerprinter.fingerprintPages(document);
    final groupedPages = <String, List<IngestedPdfPage>>{};
    final fingerprintByHash = <String, LayoutFingerprint>{};

    for (final page in document.pages) {
      final fp = pageFingerprints[page.pageNumber];
      if (fp == null) continue;
      groupedPages.putIfAbsent(fp.layoutHash, () => []).add(page);
      fingerprintByHash.putIfAbsent(fp.layoutHash, () => fp);
    }

    if (groupedPages.isEmpty) {
      return Failure(
        ValidationFailure(
          'Could not fingerprint layout for ${document.fileName}.',
        ),
      );
    }

    final vendorName = confirmedDraft.vendorName.trim().isNotEmpty
        ? confirmedDraft.vendorName.trim()
        : 'Unknown Lab';
    final learnedTemplates = <LearnedLayoutTemplate>[];
    AppFailure? lastFailure;

    for (final entry in groupedPages.entries) {
      final groupPages = entry.value;
      final groupFp = fingerprintByHash[entry.key]!;
      final groupPageNumbers = groupPages.map((p) => p.pageNumber).toSet();
      final groupObservations = groupedPages.length == 1
          ? confirmedDraft.observations
          : confirmedDraft.observations
                .where((o) => groupPageNumbers.contains(o.sourcePage))
                .toList();
      if (groupObservations.isEmpty) continue;

      final mappingResult = _inferColumnMapping(
        pages: groupPages,
        fingerprint: groupFp,
        observations: groupObservations,
      );
      if (mappingResult is Failure<TemplateColumnMapping>) {
        lastFailure = mappingResult.error;
        continue;
      }
      final columnMapping =
          (mappingResult as Success<TemplateColumnMapping>).value;

      final labelRules = <String, LearnedLabelRule>{};
      for (final obs in groupObservations) {
        final norm = LayoutFingerprinter.normalizeLabel(obs.rawLabel);
        if (norm.isEmpty) continue;
        labelRules[norm] = LearnedLabelRule(
          normalizedRawLabel: norm,
          canonicalCode: obs.canonicalCode,
          canonicalName: obs.canonicalName,
          defaultUnit: obs.unit,
        );
      }

      final template = LearnedLayoutTemplate(
        id: 'tpl-${groupFp.layoutHash.substring(0, 16)}',
        vendorName: vendorName,
        layoutHash: groupFp.layoutHash,
        delimiter: groupFp.delimiter,
        expectedColumnCount: groupFp.columnCount,
        headerColumns: groupFp.headerColumns,
        columnBuckets: groupFp.columnBuckets,
        columnMapping: columnMapping,
        labelRules: labelRules,
        confirmedCount: 1,
        updatedAt: DateTime.now().toUtc(),
      );

      final saved = await repository.upsertConfirmedTemplate(template);
      if (saved is Failure<LearnedLayoutTemplate>) {
        return Failure(saved.error);
      }
      learnedTemplates.add((saved as Success<LearnedLayoutTemplate>).value);
    }

    if (learnedTemplates.isEmpty) {
      return Failure(
        lastFailure ??
            ValidationFailure(
              'Could not learn any layout template from ${document.fileName}.',
            ),
      );
    }

    return Success(learnedTemplates);
  }

  Result<TemplateColumnMapping> _inferColumnMapping({
    required List<IngestedPdfPage> pages,
    required LayoutFingerprint fingerprint,
    required List<ExtractedObservationDraft> observations,
  }) {
    if (fingerprint.delimiter == TemplateDelimiter.colonKeyValue) {
      return const Success(
        TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          isKeyValueFormat: true,
        ),
      );
    }

    final pageRows = <int, List<List<String>>>{};
    final allRows = <List<String>>[];
    for (final page in pages) {
      final rows = <List<String>>[];
      for (final line in SpatialPageTextFormatter.formatPageLines(page)) {
        if (LayoutFingerprinter.isIgnoredNonDataLine(line) ||
            LayoutFingerprinter.isTableHeaderLine(line)) {
          continue;
        }
        final cells = LayoutFingerprinter.splitRowCells(
          line,
          fingerprint.delimiter,
        );
        if (cells.length >= 2) {
          rows.add(cells);
          allRows.add(cells);
        }
      }
      pageRows[page.pageNumber] = rows;
    }

    final labelVotes = <int, int>{};
    final valueVotes = <int, int>{};
    final unitVotes = <int, int>{};
    final refVotes = <int, int>{};
    final flagVotes = <int, int>{};
    var inlineUnitVotes = 0;

    for (final obs in observations) {
      final targetLabel = LayoutFingerprinter.normalizeLabel(obs.rawLabel);
      if (targetLabel.isEmpty) continue;

      final candidates = pageRows[obs.sourcePage] ?? allRows;
      List<String>? matchedRow;
      int? matchedLabelCol;

      for (final row in candidates) {
        for (var i = 0; i < row.length; i++) {
          if (LayoutFingerprinter.normalizeLabel(row[i]) == targetLabel) {
            matchedRow = row;
            matchedLabelCol = i;
            break;
          }
        }
        if (matchedRow != null) break;
      }

      if (matchedRow == null && candidates != allRows) {
        for (final row in allRows) {
          for (var i = 0; i < row.length; i++) {
            if (LayoutFingerprinter.normalizeLabel(row[i]) == targetLabel) {
              matchedRow = row;
              matchedLabelCol = i;
              break;
            }
          }
          if (matchedRow != null) break;
        }
      }

      if (matchedRow == null || matchedLabelCol == null) continue;
      labelVotes[matchedLabelCol] = (labelVotes[matchedLabelCol] ?? 0) + 1;

      int? matchedValueCol;
      for (var i = 0; i < matchedRow.length; i++) {
        if (i == matchedLabelCol) continue;
        final cleaned = _stripFlag(matchedRow[i]);
        if (cleaned.isEmpty) continue;

        if (obs.numericValue != null) {
          final numMatch = _numberPrefixRegex.firstMatch(cleaned);
          if (numMatch != null) {
            final parsedNum = double.tryParse(numMatch.group(1)!);
            if (parsedNum != null &&
                (parsedNum - obs.numericValue!).abs() <= 1e-3) {
              final trailing = _stripFlag((numMatch.group(2) ?? '').trim());
              if (trailing.isEmpty ||
                  (obs.unit != null &&
                      UnitNormalizer.canonicalize(trailing) == obs.unit)) {
                valueVotes[i] = (valueVotes[i] ?? 0) + 1;
                matchedValueCol = i;
                if (trailing.isNotEmpty) {
                  inlineUnitVotes++;
                }
                break;
              }
            }
          }
        } else if (obs.textValue != null &&
            cleaned.toLowerCase() == obs.textValue!.trim().toLowerCase()) {
          valueVotes[i] = (valueVotes[i] ?? 0) + 1;
          matchedValueCol = i;
          break;
        }
      }

      for (var i = 0; i < matchedRow.length; i++) {
        if (i == matchedLabelCol || i == matchedValueCol) continue;
        final rawCell = matchedRow[i].trim();
        final cleaned = _stripFlag(rawCell);

        if (_flagTokenRegex.hasMatch(rawCell)) {
          flagVotes[i] = (flagVotes[i] ?? 0) + 1;
          continue;
        }

        if (obs.unit != null &&
            cleaned.isNotEmpty &&
            UnitNormalizer.canonicalize(cleaned) == obs.unit) {
          unitVotes[i] = (unitVotes[i] ?? 0) + 1;
          continue;
        }

        final matchesRawRef =
            obs.rawReferenceText != null &&
            LayoutFingerprinter.normalizeLabel(cleaned) ==
                LayoutFingerprinter.normalizeLabel(obs.rawReferenceText!);
        var matchesNumericRef = false;
        if (!matchesRawRef && (obs.refLow != null || obs.refHigh != null)) {
          final parsedRange = LlmExtractionJsonParser.parseReferenceRange(
            cleaned,
          );
          if (parsedRange != null &&
              parsedRange.low == obs.refLow &&
              parsedRange.high == obs.refHigh) {
            matchesNumericRef = true;
          }
        }
        if (matchesRawRef || matchesNumericRef) {
          refVotes[i] = (refVotes[i] ?? 0) + 1;
        }
      }
    }

    final usedCols = <int>{};
    var labelCol = _topVoted(labelVotes, excluded: usedCols);
    labelCol ??= _headerMatch(fingerprint.headerColumns, const {
      'test',
      'tests',
      'analyte',
      'parameter',
      'investigation',
      'component',
    }, excluded: usedCols);
    if (labelCol != null) usedCols.add(labelCol);

    var valueCol = _topVoted(valueVotes, excluded: usedCols);
    valueCol ??= _headerMatch(fingerprint.headerColumns, const {
      'result',
      'results',
      'value',
    }, excluded: usedCols);
    if (valueCol != null) usedCols.add(valueCol);

    if (labelCol == null || valueCol == null || labelCol == valueCol) {
      return const Failure(
        ValidationFailure(
          'Could not infer label and value columns for layout template.',
        ),
      );
    }

    var unitCol = _topVoted(unitVotes, excluded: usedCols);
    unitCol ??= _headerMatch(fingerprint.headerColumns, const {
      'unit',
      'units',
    }, excluded: usedCols);
    if (unitCol != null) usedCols.add(unitCol);

    var refCol = _topVoted(refVotes, excluded: usedCols);
    refCol ??= _headerMatch(fingerprint.headerColumns, const {
      'reference',
      'ref',
      'range',
      'interval',
      'normal',
      'biological',
    }, excluded: usedCols);
    if (refCol != null) usedCols.add(refCol);

    var flagCol = _topVoted(flagVotes, excluded: usedCols);
    flagCol ??= _headerMatch(fingerprint.headerColumns, const {
      'flag',
      'status',
    }, excluded: usedCols);

    return Success(
      TemplateColumnMapping(
        labelColumn: labelCol,
        valueColumn: valueCol,
        unitColumn: unitCol,
        referenceColumn: refCol,
        flagColumn: flagCol,
        valueIncludesUnit: inlineUnitVotes > 0 && unitCol == null,
        isKeyValueFormat: false,
      ),
    );
  }

  static int? _topVoted(Map<int, int> votes, {required Set<int> excluded}) {
    final eligible = votes.entries
        .where((e) => !excluded.contains(e.key))
        .toList();
    if (eligible.isEmpty) return null;
    eligible.sort((a, b) => b.value.compareTo(a.value));
    return eligible.first.key;
  }

  static int? _headerMatch(
    List<String> headerColumns,
    Set<String> keywords, {
    required Set<int> excluded,
  }) {
    for (var i = 0; i < headerColumns.length; i++) {
      if (excluded.contains(i)) continue;
      final tokens = headerColumns[i]
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toSet();
      if (tokens.intersection(keywords).isNotEmpty) {
        return i;
      }
    }
    return null;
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
}
