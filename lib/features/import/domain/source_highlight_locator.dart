import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';

class NormalizedHighlightBox extends Equatable {
  const NormalizedHighlightBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  @override
  List<Object?> get props => [left, top, right, bottom];
}

class SourceHighlightLocator {
  static NormalizedHighlightBox? locateHighlight({
    required IngestedPdfPage page,
    String? snippet,
    String? label,
  }) {
    if (page.blocks.isEmpty || page.width <= 0 || page.height <= 0) {
      return null;
    }

    final normSnippet = _normalize(snippet ?? '');
    final normLabel = _normalize(label ?? '');
    if (normSnippet.isEmpty && normLabel.isEmpty) {
      return null;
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

    final normalizedBlocks = <_NormalizedBlock>[];
    for (final block in page.blocks) {
      if (block.text.trim().isEmpty) continue;
      final rawTop = useBottomUp ? page.height - block.top : block.top;
      final rawBottom = useBottomUp ? page.height - block.bottom : block.bottom;
      normalizedBlocks.add(
        _NormalizedBlock(
          text: block.text.trim(),
          left: min(block.left, block.right),
          top: min(rawTop, rawBottom),
          right: max(block.left, block.right),
          bottom: max(rawTop, rawBottom),
        ),
      );
    }

    if (normalizedBlocks.isEmpty) return null;

    normalizedBlocks.sort((a, b) {
      final topDiff = (a.midY - b.midY).abs();
      if (topDiff > 6.0) return a.midY.compareTo(b.midY);
      return a.left.compareTo(b.left);
    });

    final rows = <List<_NormalizedBlock>>[];
    for (final block in normalizedBlocks) {
      if (rows.isEmpty) {
        rows.add([block]);
        continue;
      }
      final currentRow = rows.last;
      final rowMidY =
          currentRow.fold<double>(0, (sum, b) => sum + b.midY) /
          currentRow.length;
      if ((block.midY - rowMidY).abs() <= 6.0) {
        currentRow.add(block);
      } else {
        rows.add([block]);
      }
    }

    final snippetTokens = _tokens(normSnippet);
    final labelTokens = _tokens(normLabel);

    List<_NormalizedBlock>? bestRow;
    var bestScore = 0;

    for (final row in rows) {
      row.sort((a, b) => a.left.compareTo(b.left));
      final rowNorm = _normalize(row.map((b) => b.text).join(' '));
      if (rowNorm.isEmpty) continue;

      var score = 0;
      if (normSnippet.isNotEmpty && rowNorm.contains(normSnippet)) {
        score = 1000 + normSnippet.length;
      } else if (normLabel.isNotEmpty && rowNorm.contains(normLabel)) {
        score = 500 + normLabel.length;
        if (snippetTokens.isNotEmpty) {
          final rowTokens = _tokens(rowNorm);
          score += rowTokens.intersection(snippetTokens).length * 20;
        }
      } else {
        final rowTokens = _tokens(rowNorm);
        final snippetHits = rowTokens.intersection(snippetTokens).length;
        final labelHits = rowTokens.intersection(labelTokens).length;
        if (snippetHits >= 2 ||
            (labelTokens.isNotEmpty && labelHits == labelTokens.length)) {
          score = (snippetHits * 25) + (labelHits * 40);
        }
      }

      if (score > bestScore) {
        bestScore = score;
        bestRow = row;
      }
    }

    if (bestRow == null || bestScore <= 0) return null;

    var minLeft = bestRow.first.left;
    var minTop = bestRow.first.top;
    var maxRight = bestRow.first.right;
    var maxBottom = bestRow.first.bottom;
    for (final block in bestRow.skip(1)) {
      minLeft = min(minLeft, block.left);
      minTop = min(minTop, block.top);
      maxRight = max(maxRight, block.right);
      maxBottom = max(maxBottom, block.bottom);
    }

    final left = ((minLeft - 4.0).clamp(0.0, page.width)) / page.width;
    final top = ((minTop - 2.0).clamp(0.0, page.height)) / page.height;
    final right = ((maxRight + 4.0).clamp(0.0, page.width)) / page.width;
    final bottom = ((maxBottom + 2.0).clamp(0.0, page.height)) / page.height;

    if (right <= left || bottom <= top) return null;

    return NormalizedHighlightBox(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
    );
  }

  static String _normalize(String raw) {
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static Set<String> _tokens(String normalized) {
    if (normalized.isEmpty) return const {};
    return normalized.split(' ').where((token) => token.length >= 2).toSet();
  }
}

class _NormalizedBlock {
  const _NormalizedBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get midY => (top + bottom) / 2;
}
