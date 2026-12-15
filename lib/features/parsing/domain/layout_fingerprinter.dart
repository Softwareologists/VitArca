import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';
import 'package:open_health/features/parsing/domain/spatial_page_text_formatter.dart';

class LayoutFingerprinter {
  const LayoutFingerprinter();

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
  static const Set<String> _headerTokens = {
    'test',
    'tests',
    'analyte',
    'parameter',
    'investigation',
    'component',
    'result',
    'results',
    'value',
    'unit',
    'units',
    'reference',
    'ref',
    'range',
    'interval',
    'normal',
    'flag',
    'status',
    'method',
    'biological',
  };
  static final RegExp _pureDateOrNumberRegex = RegExp(r'^[\d\s/\-.:,]+$');
  static final RegExp _numericValueRegex = RegExp(r'^[+-]?\d+(?:\.\d+)?$');
  static final RegExp _rangePatternRegex = RegExp(
    r'(?:-?\d+(?:\.\d+)?\s*(?:-|–|—|\bto\b)\s*-?\d+(?:\.\d+)?)|'
    r'(?:^(?:<=|<|>=|>|≤|≥)\s*-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );

  static String normalizeLabel(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool isTableHeaderLine(String line) {
    final words = line
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toSet();
    return words.intersection(_headerTokens).length >= 2;
  }

  static bool isIgnoredNonDataLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return true;
    if (_separatorOnlyRegex.hasMatch(trimmed)) return true;
    if (_pageFooterRegex.hasMatch(trimmed)) return true;
    if (_metadataKeyRegex.hasMatch(trimmed)) return true;
    return false;
  }

  static TemplateDelimiter? detectTabularDelimiter(String line) {
    if (line.contains('|')) return TemplateDelimiter.pipe;
    if (line.contains('\t')) return TemplateDelimiter.tab;
    if (RegExp(r'\s{2,}').hasMatch(line)) return TemplateDelimiter.multiSpace;
    return null;
  }

  static List<String> splitRowCells(String line, TemplateDelimiter delimiter) {
    final List<String> raw;
    switch (delimiter) {
      case TemplateDelimiter.pipe:
        raw = line.split('|');
      case TemplateDelimiter.tab:
        raw = line.split('\t');
      case TemplateDelimiter.multiSpace:
        raw = line.split(RegExp(r'\s{2,}'));
      case TemplateDelimiter.colonKeyValue:
        final colonIdx = line.indexOf(':');
        if (colonIdx <= 0) return const [];
        raw = [line.substring(0, colonIdx), line.substring(colonIdx + 1)];
    }
    return raw.map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
  }

  static String extractVendorSignature(List<String> firstPageLines) {
    for (final line in firstPageLines.take(10)) {
      final trimmed = line.trim();
      if (isIgnoredNonDataLine(trimmed)) continue;
      if (isTableHeaderLine(trimmed)) continue;
      if (_pureDateOrNumberRegex.hasMatch(trimmed)) continue;
      if (detectTabularDelimiter(trimmed) != null) continue;
      if (!RegExp(r'[A-Za-z]').hasMatch(trimmed)) continue;

      final normalized = trimmed
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z\s]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (normalized.isNotEmpty) {
        return normalized;
      }
    }
    return 'generic_lab';
  }

  LayoutFingerprint? fingerprint(IngestedPdfDocument document) {
    if (document.pages.isEmpty) return null;

    final pageLinesByPage = <int, List<String>>{};
    for (final page in document.pages) {
      final lines = SpatialPageTextFormatter.formatPageLines(page);
      if (lines.isNotEmpty) {
        pageLinesByPage[page.pageNumber] = lines;
      }
    }
    if (pageLinesByPage.isEmpty) return null;

    final firstPage = document.pages.first;
    final firstPageLines =
        pageLinesByPage[firstPage.pageNumber] ?? pageLinesByPage.values.first;
    final vendorSignature = extractVendorSignature(firstPageLines);

    final scanPageCount = min(3, document.pages.length);
    for (var i = 0; i < scanPageCount; i++) {
      final page = document.pages[i];
      final lines = pageLinesByPage[page.pageNumber] ?? const <String>[];
      for (final line in lines) {
        if (!isTableHeaderLine(line)) continue;
        final delimiter = detectTabularDelimiter(line);
        if (delimiter == null) continue;
        final rawCells = splitRowCells(line, delimiter);
        if (rawCells.length < 2) continue;

        final headerColumns = rawCells.map(normalizeLabel).toList();
        final columnCount = headerColumns.length;
        final buckets = _extractColumnBuckets(page, headerLine: line);
        final rowShape = 'H:${headerColumns.join('|')}';

        return LayoutFingerprint(
          layoutHash: _computeHash(
            vendorSignature: vendorSignature,
            delimiter: delimiter,
            columnCount: columnCount,
            headerColumns: headerColumns,
            columnBuckets: buckets,
            rowShapeSignature: rowShape,
          ),
          vendorSignature: vendorSignature,
          delimiter: delimiter,
          columnCount: columnCount,
          headerColumns: headerColumns,
          columnBuckets: buckets,
          rowShapeSignature: rowShape,
        );
      }
    }

    // Headerless fallback across first 3 pages.
    final delimiterVotes = <TemplateDelimiter, int>{};
    final samplesByDelimiter =
        <
          TemplateDelimiter,
          List<({int colCount, String shape, int pageNum, String line})>
        >{};

    for (var i = 0; i < scanPageCount; i++) {
      final page = document.pages[i];
      final lines = pageLinesByPage[page.pageNumber] ?? const <String>[];
      for (final line in lines) {
        if (isIgnoredNonDataLine(line) || isTableHeaderLine(line)) continue;
        final tabDelim = detectTabularDelimiter(line);
        if (tabDelim != null) {
          final cells = splitRowCells(line, tabDelim);
          if (cells.length >= 2) {
            delimiterVotes[tabDelim] = (delimiterVotes[tabDelim] ?? 0) + 1;
            samplesByDelimiter.putIfAbsent(tabDelim, () => []).add((
              colCount: cells.length,
              shape: _classifyRowShape(cells),
              pageNum: page.pageNumber,
              line: line,
            ));
            continue;
          }
        }
        final colonIdx = line.indexOf(':');
        if (colonIdx > 0) {
          final before = line.substring(0, colonIdx).trim();
          final after = line.substring(colonIdx + 1).trim();
          if (before.length >= 2 &&
              before.length <= 80 &&
              RegExp(r'[A-Za-z]').hasMatch(before) &&
              after.isNotEmpty) {
            delimiterVotes[TemplateDelimiter.colonKeyValue] =
                (delimiterVotes[TemplateDelimiter.colonKeyValue] ?? 0) + 1;
            samplesByDelimiter
                .putIfAbsent(TemplateDelimiter.colonKeyValue, () => [])
                .add((
                  colCount: 2,
                  shape: 'KV',
                  pageNum: page.pageNumber,
                  line: line,
                ));
          }
        }
      }
    }

    if (delimiterVotes.isEmpty) return null;

    final sortedDelimiters = delimiterVotes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final dominantDelimiter = sortedDelimiters.first.key;
    final samples = samplesByDelimiter[dominantDelimiter]!;

    final colCounts = <int, int>{};
    final shapeCounts = <String, int>{};
    for (final s in samples) {
      colCounts[s.colCount] = (colCounts[s.colCount] ?? 0) + 1;
      shapeCounts[s.shape] = (shapeCounts[s.shape] ?? 0) + 1;
    }
    final modalColCount =
        (colCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;
    final modalShape =
        (shapeCounts.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;

    final sampleForBuckets = samples.firstWhere(
      (s) => s.colCount == modalColCount,
      orElse: () => samples.first,
    );
    final bucketPage = document.pages.firstWhere(
      (p) => p.pageNumber == sampleForBuckets.pageNum,
      orElse: () => firstPage,
    );
    final buckets = dominantDelimiter == TemplateDelimiter.colonKeyValue
        ? const <int>[]
        : _extractColumnBuckets(bucketPage, headerLine: sampleForBuckets.line);

    return LayoutFingerprint(
      layoutHash: _computeHash(
        vendorSignature: vendorSignature,
        delimiter: dominantDelimiter,
        columnCount: modalColCount,
        headerColumns: const [],
        columnBuckets: buckets,
        rowShapeSignature: modalShape,
      ),
      vendorSignature: vendorSignature,
      delimiter: dominantDelimiter,
      columnCount: modalColCount,
      headerColumns: const [],
      columnBuckets: buckets,
      rowShapeSignature: modalShape,
    );
  }

  static String _classifyRowShape(List<String> cells) {
    return cells
        .map((cell) {
          final cleaned = cell.trim();
          if (_rangePatternRegex.hasMatch(cleaned)) return 'R';
          if (_numericValueRegex.hasMatch(cleaned)) return 'N';
          if (cleaned.length <= 14 &&
              RegExp(r'^[A-Za-z%/\^\*\d.\[\]]+$').hasMatch(cleaned) &&
              (cleaned.contains('/') || cleaned == '%')) {
            return 'U';
          }
          return 'L';
        })
        .join('|');
  }

  static List<int> _extractColumnBuckets(
    IngestedPdfPage page, {
    required String headerLine,
  }) {
    if (page.blocks.isEmpty || page.width <= 0) {
      return const [];
    }

    var bottomUpCount = 0;
    var topDownCount = 0;
    for (final block in page.blocks) {
      if ((block.top - block.bottom).abs() < 0.01) continue;
      if (block.top > block.bottom) {
        bottomUpCount++;
      } else {
        topDownCount++;
      }
    }
    final useBottomUp = bottomUpCount > topDownCount;

    final positioned = <({String text, double y, double left, double right})>[];
    for (final block in page.blocks) {
      final cleaned = block.text
          .replaceAll(RegExp(r'[\x00-\x08\x0b-\x1f]'), '')
          .trim();
      if (cleaned.isEmpty) continue;
      final y = useBottomUp
          ? (page.height > 0 ? page.height - block.top : -block.top)
          : block.top;
      positioned.add((
        text: cleaned,
        y: y,
        left: block.left,
        right: block.right,
      ));
    }
    if (positioned.isEmpty) return const [];

    positioned.sort((a, b) => a.y.compareTo(b.y));

    final normalizedTarget = normalizeLabel(headerLine);
    var rowStart = 0;
    var rowAnchorY = positioned.first.y;

    for (var i = 1; i <= positioned.length; i++) {
      final flushRow =
          i == positioned.length || (positioned[i].y - rowAnchorY).abs() > 4.0;
      if (!flushRow) continue;

      final row = positioned.sublist(rowStart, i)
        ..sort((a, b) => a.left.compareTo(b.left));
      final rowText = row.map((b) => b.text).join(' ');
      if (normalizeLabel(rowText) == normalizedTarget) {
        final spans = <({double left, double right})>[];
        var spanLeft = row.first.left;
        var spanRight = row.first.right;

        for (var j = 1; j < row.length; j++) {
          final next = row[j];
          final gap = next.left - spanRight;
          if (gap > 8.0) {
            spans.add((left: spanLeft, right: spanRight));
            spanLeft = next.left;
            spanRight = next.right;
          } else {
            spanRight = max(spanRight, next.right);
          }
        }
        spans.add((left: spanLeft, right: spanRight));

        return spans
            .map(
              (s) => (((s.left + s.right) / 2.0) / page.width * 10)
                  .round()
                  .clamp(0, 10),
            )
            .toList();
      }

      if (i < positioned.length) {
        rowStart = i;
        rowAnchorY = positioned[i].y;
      }
    }

    return const [];
  }

  static String _computeHash({
    required String vendorSignature,
    required TemplateDelimiter delimiter,
    required int columnCount,
    required List<String> headerColumns,
    required List<int> columnBuckets,
    required String rowShapeSignature,
  }) {
    final canonical =
        'v1|vendor=$vendorSignature|delim=${delimiter.wireValue}'
        '|cols=$columnCount|headers=${headerColumns.join(',')}'
        '|buckets=${columnBuckets.join(',')}|shape=$rowShapeSignature';
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}
