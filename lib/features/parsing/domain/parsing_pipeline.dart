import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/ingestion/domain/pdf_document_models.dart';
import 'package:open_health/features/parsing/domain/parsed_report_draft.dart';
import 'package:open_health/features/parsing/domain/report_extractor.dart';

class ParsingPipeline {
  const ParsingPipeline({
    required this.extractors,
    this.minConfidenceThreshold = 0.65,
  });

  final List<ReportExtractor> extractors;
  final double minConfidenceThreshold;

  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot parse PDF document with zero pages.'),
      );
    }

    ParsedReportDraft? bestDraft;
    final warnings = <String>[];

    for (final extractor in extractors) {
      if (!extractor.isAvailable) continue;

      Result<ParsedReportDraft> outcome;
      try {
        outcome = await extractor.extract(document);
      } catch (error) {
        warnings.add('${extractor.extractorId} threw an exception: $error');
        continue;
      }

      if (outcome is Failure<ParsedReportDraft>) {
        warnings.add(
          '${extractor.extractorId} failed: ${outcome.error.message}',
        );
        continue;
      }

      final draft = (outcome as Success<ParsedReportDraft>).value;
      if (draft.observations.isEmpty) {
        warnings.add('${extractor.extractorId} extracted zero observations.');
        continue;
      }

      if (draft.overallConfidence >= minConfidenceThreshold) {
        return Success(
          warnings.isEmpty
              ? draft
              : draft.copyWith(warnings: [...draft.warnings, ...warnings]),
        );
      }

      warnings.add(
        '${extractor.extractorId} returned low confidence '
        '(${draft.overallConfidence.toStringAsFixed(2)}).',
      );
      if (bestDraft == null ||
          draft.overallConfidence > bestDraft.overallConfidence) {
        bestDraft = draft;
      }
    }

    if (bestDraft != null) {
      return Success(
        bestDraft.copyWith(warnings: [...bestDraft.warnings, ...warnings]),
      );
    }

    final detail = warnings.isEmpty
        ? 'No available extractors could parse ${document.fileName}.'
        : warnings.join(' | ');
    return Failure(ParsingFailure(detail));
  }
}
