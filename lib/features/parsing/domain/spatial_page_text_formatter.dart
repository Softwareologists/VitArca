import 'dart:math';

import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';

class SpatialPageTextFormatter {
  static final RegExp _controlCharsRegex = RegExp(r'[\x00-\x08\x0b-\x1f]');
  static final RegExp _wideSpacesRegex = RegExp(r' {4,}');

  static const Set<String> _chunkHeaderTokens = {
    'test',
    'tests',
    'analyte',
    'parameter',
    'investigation',
    'result',
    'results',
    'unit',
    'units',
    'reference',
    'interval',
    'range',
    'flag',
    'value',
  };

  static String formatPageText(IngestedPdfPage page) =>
      formatPageLines(page).join('\n');

  static List<String> formatPageLines(IngestedPdfPage page) {
    if (page.blocks.isNotEmpty) {
      return _formatBlockLines(page.blocks, pageHeight: page.height);
    }

    final cleaned = page.fullText.replaceAll(_controlCharsRegex, '');
    if (cleaned.trim().isEmpty) return const [];

    return cleaned
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim().replaceAll(_wideSpacesRegex, '   '))
        .where((line) => line.isNotEmpty)
        .toList();
  }

  static List<String> splitPageIntoStickyChunks(
    String pageText, {
    int maxLinesNoChunk = 22,
    int chunkSize = 14,
    int stride = 11,
  }) {
    final lines = pageText
        .split(RegExp(r'\r?\n'))
        .map((ln) => ln.trim())
        .where((ln) => ln.isNotEmpty)
        .toList();
    if (lines.length <= maxLinesNoChunk) {
      return [pageText];
    }

    var headerLines = <String>[];
    var bodyStart = 0;
    final scanLimit = min(35, lines.length);
    for (var i = 0; i < scanLimit; i++) {
      final words = RegExp(r'[a-z]+')
          .allMatches(lines[i].toLowerCase())
          .map((m) => m.group(0)!)
          .toSet();
      if (words.intersection(_chunkHeaderTokens).length >= 2) {
        headerLines = [lines[i]];
        bodyStart = i + 1;
        break;
      }
    }
    if (headerLines.isEmpty) {
      final takeCount = min(2, lines.length);
      headerLines = lines.take(takeCount).toList();
      bodyStart = takeCount;
    }

    final body = lines.sublist(bodyStart);
    if (body.length <= 16) {
      return [pageText];
    }

    final chunks = <String>[];
    var idx = 0;
    while (idx < body.length) {
      final end = min(idx + chunkSize, body.length);
      chunks.add([...headerLines, ...body.sublist(idx, end)].join('\n'));
      if (end >= body.length) break;
      idx += stride;
    }
    return chunks;
  }

  static List<String> _formatBlockLines(
    List<PdfTextBlock> blocks, {
    required double pageHeight,
  }) {
    var bottomUpCount = 0;
    var topDownCount = 0;
    for (final block in blocks) {
      if ((block.top - block.bottom).abs() < 0.01) continue;
      if (block.top > block.bottom) {
        bottomUpCount++;
      } else {
        topDownCount++;
      }
    }
    final useBottomUp = bottomUpCount > topDownCount;

    final positioned = <({String text, double y, double left, double right})>[];
    for (final block in blocks) {
      final cleaned = block.text.replaceAll(_controlCharsRegex, '').trim();
      if (cleaned.isEmpty) continue;
      final y = useBottomUp
          ? (pageHeight > 0 ? pageHeight - block.top : -block.top)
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

    final lines = <String>[];
    var rowStart = 0;
    var rowAnchorY = positioned.first.y;

    for (var i = 1; i <= positioned.length; i++) {
      final flushRow =
          i == positioned.length || (positioned[i].y - rowAnchorY).abs() > 4.0;
      if (!flushRow) continue;

      final row = positioned.sublist(rowStart, i)
        ..sort((a, b) => a.left.compareTo(b.left));
      final buffer = StringBuffer(row.first.text);
      var prevRight = row.first.right;

      for (var j = 1; j < row.length; j++) {
        final next = row[j];
        final gap = next.left - prevRight;
        if (gap > 8.0) {
          buffer.write('   ');
        } else if (gap > 1.0) {
          buffer.write(' ');
        }
        buffer.write(next.text);
        prevRight = max(prevRight, next.right);
      }

      final line = buffer.toString().trim().replaceAll(_wideSpacesRegex, '   ');
      if (line.isNotEmpty) {
        lines.add(line);
      }

      if (i < positioned.length) {
        rowStart = i;
        rowAnchorY = positioned[i].y;
      }
    }

    return lines;
  }
}
