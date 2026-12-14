import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/ingestion/domain/pdf_engine.dart';

class TestPdfEngine implements PdfEngine {
  @override
  Future<Result<List<IngestedPdfPage>>> extractPages(Uint8List pdfBytes) async {
    final rawLatin = latin1.decode(pdfBytes, allowInvalid: true);
    if (!rawLatin.startsWith('%PDF-')) {
      return const Failure(ParsingFailure('Invalid PDF binary.'));
    }

    final pageCount = RegExp(r'/Type\s*/Page\b(?!s)')
        .allMatches(rawLatin)
        .length;
    final count = pageCount == 0 ? 1 : pageCount;

    final streams = _extractDecodedStreams(pdfBytes, rawLatin);
    final pageTexts = <String>[];
    final pageBlocks = <List<PdfTextBlock>>[];

    for (final streamText in streams) {
      final extracted = _extractTextOperators(streamText);
      if (extracted.isNotEmpty) {
        pageTexts.add(extracted.join('\n'));
        pageBlocks.add([
          for (var i = 0; i < extracted.length; i++)
            PdfTextBlock(
              text: extracted[i],
              left: 40,
              top: 40.0 + (i * 18.0),
              right: 540,
              bottom: 54.0 + (i * 18.0),
            ),
        ]);
      }
    }

    final pages = <IngestedPdfPage>[];
    for (var i = 0; i < count; i++) {
      final text = i < pageTexts.length ? pageTexts[i] : '';
      final blocks = i < pageBlocks.length
          ? pageBlocks[i]
          : const <PdfTextBlock>[];
      pages.add(
        IngestedPdfPage(
          pageNumber: i + 1,
          width: 595.28,
          height: 841.89,
          fullText: text,
          blocks: blocks,
          isLikelyScanned: text.replaceAll(RegExp(r'\s+'), '').length < 25,
        ),
      );
    }

    return Success(pages);
  }

  @override
  Future<Result<RenderedPagePreview>> renderPage(
    Uint8List pdfBytes, {
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    final pagesResult = await extractPages(pdfBytes);
    if (pagesResult is Failure<List<IngestedPdfPage>>) {
      return Failure(pagesResult.error);
    }
    final pages = (pagesResult as Success<List<IngestedPdfPage>>).value;
    if (pageNumber < 1 || pageNumber > pages.length) {
      return Failure(
        ValidationFailure(
          'Page $pageNumber out of bounds (1..${pages.length}).',
        ),
      );
    }
    final page = pages[pageNumber - 1];
    final w = (page.width * targetDpi / 72.0).round();
    final h = (page.height * targetDpi / 72.0).round();
    return Success(
      RenderedPagePreview(
        pageNumber: pageNumber,
        width: w,
        height: h,
        rgbaBytes: Uint8List(w * h * 4),
      ),
    );
  }

  List<String> _extractDecodedStreams(Uint8List bytes, String rawLatin) {
    final decoded = <String>[];
    final pattern = RegExp(r'stream\r?\n');
    for (final match in pattern.allMatches(rawLatin)) {
      final start = match.end;
      final endIdx = rawLatin.indexOf('endstream', start);
      if (endIdx < 0) continue;

      final dictStart = rawLatin.lastIndexOf('<<', match.start);
      final dictText = dictStart >= 0
          ? rawLatin.substring(dictStart, match.start)
          : '';
      var sliceEnd = endIdx;
      while (sliceEnd > start &&
          (bytes[sliceEnd - 1] == 0x0A || bytes[sliceEnd - 1] == 0x0D)) {
        sliceEnd--;
      }
      final streamBytes = bytes.sublist(start, sliceEnd);

      if (dictText.contains('/FlateDecode')) {
        try {
          decoded.add(
            latin1.decode(zlib.decode(streamBytes), allowInvalid: true),
          );
          continue;
        } catch (_) {
          // Ignore non-text or malformed compressed image streams.
        }
      } else {
        decoded.add(latin1.decode(streamBytes, allowInvalid: true));
      }
    }
    return decoded;
  }

  List<String> _extractTextOperators(String contentStream) {
    final positioned = <({double y, double x, String text})>[];
    final btEt = RegExp(r'BT([\s\S]*?)ET');
    final tmRegex = RegExp(
      r'(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+Tm',
    );
    final tdRegex = RegExp(r'(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+Td');
    final literalRegex = RegExp(r'\(([^()\\]*(?:\\.[^()\\]*)*)\)');

    for (final block in btEt.allMatches(contentStream)) {
      final body = block.group(1) ?? '';
      var x = 40.0;
      var y = 0.0;
      final tm = tmRegex.firstMatch(body);
      if (tm != null) {
        x = double.tryParse(tm.group(5) ?? '') ?? x;
        y = double.tryParse(tm.group(6) ?? '') ?? y;
      } else {
        final td = tdRegex.firstMatch(body);
        if (td != null) {
          x = double.tryParse(td.group(1) ?? '') ?? x;
          y = double.tryParse(td.group(2) ?? '') ?? y;
        }
      }

      final buffer = StringBuffer();
      for (final m in literalRegex.allMatches(body)) {
        final raw = m.group(1) ?? '';
        buffer.write(
          raw
              .replaceAll(r'\(', '(')
              .replaceAll(r'\)', ')')
              .replaceAll(r'\\', r'\'),
        );
      }
      final text = buffer.toString().trim();
      if (text.isNotEmpty) {
        positioned.add((y: y, x: x, text: text));
      }
    }

    if (positioned.isEmpty) return const [];

    positioned.sort((a, b) {
      final yCmp = b.y.compareTo(a.y);
      if ((a.y - b.y).abs() > 2.0) return yCmp;
      return a.x.compareTo(b.x);
    });

    final lines = <String>[];
    var currentY = positioned.first.y;
    var currentWords = <String>[];
    for (final item in positioned) {
      if ((item.y - currentY).abs() > 2.0) {
        lines.add(currentWords.join(' '));
        currentWords = [item.text];
        currentY = item.y;
      } else {
        currentWords.add(item.text);
      }
    }
    if (currentWords.isNotEmpty) {
      lines.add(currentWords.join(' '));
    }
    return lines;
  }
}
