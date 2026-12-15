import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/parsing/domain/report_text_utils.dart';
import 'package:vitarca/features/parsing/domain/spatial_page_text_formatter.dart';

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

    final normSnippet = ReportTextUtils.normalizeLookupLabel(snippet ?? '');
    final normLabel = ReportTextUtils.normalizeLookupLabel(label ?? '');
    if (normSnippet.isEmpty && normLabel.isEmpty) {
      return null;
    }

    final rows = SpatialPageTextFormatter.groupBlocksIntoRows(
      page,
      yTolerance: 6.0,
      groupByMidY: true,
    );
    if (rows.isEmpty) return null;

    final snippetTokens = _tokens(normSnippet);
    final labelTokens = _tokens(normLabel);

    List<NormalizedPdfBlock>? bestRow;
    var bestScore = 0;

    for (final row in rows) {
      final rowNorm = ReportTextUtils.normalizeLookupLabel(
        row.map((b) => b.text).join(' '),
      );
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

  static Set<String> _tokens(String normalized) {
    if (normalized.isEmpty) return const {};
    return normalized.split(' ').where((token) => token.length >= 2).toSet();
  }
}
