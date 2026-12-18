import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/explanations/domain/facts_document.dart';
import 'package:vitarca/features/explanations/domain/lab_test_knowledge.dart';
import 'package:vitarca/features/explanations/domain/template_summary.dart';

/// The app overrides these ports in app_dependencies.dart.
final labTestKnowledgePortProvider = FutureProvider<LabTestKnowledgeRepository>(
  (ref) => throw UnimplementedError(
    'labTestKnowledgePortProvider must be overridden.',
  ),
);

final factsDocumentBuilderPortProvider = FutureProvider<FactsDocumentBuilder>(
  (ref) => throw UnimplementedError(
    'factsDocumentBuilderPortProvider must be overridden.',
  ),
);

typedef ReportSummaryArgs = ({String profileId, String reportId});

/// The report explanation, written from the facts without a model.
final reportSummaryProvider = FutureProvider.autoDispose
    .family<String, ReportSummaryArgs>((ref, args) async {
      final builder = await ref.watch(factsDocumentBuilderPortProvider.future);
      final facts = await builder.forReport(
        profileId: args.profileId,
        reportId: args.reportId,
      );
      return switch (facts) {
        Success<ReportFacts>(value: final value) => templateReportSummary(
          value,
        ),
        Failure<ReportFacts>(error: final error) => throw error,
      };
    });

/// Null when the code has no MedlinePlus entry or the asset cannot load.
final labTestEntryProvider = FutureProvider.family<LabTestEntry?, String>((
  ref,
  code,
) async {
  try {
    final knowledge = await ref.watch(labTestKnowledgePortProvider.future);
    return await knowledge.forLoinc(code);
  } on Object {
    return null;
  }
});
