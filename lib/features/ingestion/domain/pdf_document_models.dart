import 'package:equatable/equatable.dart';

class PdfTextBlock extends Equatable {
  const PdfTextBlock({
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

  @override
  List<Object?> get props => [text, left, top, right, bottom];
}

class IngestedPdfPage extends Equatable {
  const IngestedPdfPage({
    required this.pageNumber,
    required this.width,
    required this.height,
    required this.fullText,
    required this.blocks,
    required this.isLikelyScanned,
  });

  final int pageNumber;
  final double width;
  final double height;
  final String fullText;
  final List<PdfTextBlock> blocks;
  final bool isLikelyScanned;

  IngestedPdfPage copyWith({bool? isLikelyScanned}) {
    return IngestedPdfPage(
      pageNumber: pageNumber,
      width: width,
      height: height,
      fullText: fullText,
      blocks: blocks,
      isLikelyScanned: isLikelyScanned ?? this.isLikelyScanned,
    );
  }

  @override
  List<Object?> get props => [
    pageNumber,
    width,
    height,
    fullText,
    blocks,
    isLikelyScanned,
  ];
}

class IngestedPdfDocument extends Equatable {
  const IngestedPdfDocument({
    required this.fileName,
    required this.sha256,
    required this.sizeBytes,
    required this.pages,
  });

  final String fileName;
  final String sha256;
  final int sizeBytes;
  final List<IngestedPdfPage> pages;

  bool get hasScannedPages => pages.any((p) => p.isLikelyScanned);

  String get combinedText => pages.map((p) => p.fullText).join('\n\n');

  @override
  List<Object?> get props => [fileName, sha256, sizeBytes, pages];
}

class RenderedPagePreview {
  const RenderedPagePreview({
    required this.pageNumber,
    required this.width,
    required this.height,
    required this.rgbaBytes,
  });

  final int pageNumber;
  final int width;
  final int height;
  final List<int> rgbaBytes;
}
