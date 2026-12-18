import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/fhir/fhir_port_providers.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_providers.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';
import 'package:vitarca/core/storage/attachment_store.dart';
import 'package:vitarca/features/ingestion/domain/pdf_engine.dart';
import 'package:vitarca/features/records/domain/records_models.dart';
import 'package:vitarca/features/records/domain/report_deletion_service.dart';
import 'package:vitarca/features/records/domain/records_service.dart';

final attachmentStorePortProvider = Provider<AttachmentStore?>((ref) => null);

final pdfEnginePortProvider = Provider<PdfEngine?>((ref) => null);

final recordsNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final recordsServiceProvider = Provider<RecordsService>(
  (ref) => RecordsService(
    recordRepository: ref.watch(fhirRecordRepositoryPortProvider),
    metricNormalizer: ref.watch(metricNormalizerProvider),
    attachmentStore: ref.watch(attachmentStorePortProvider),
    pdfEngine: ref.watch(pdfEnginePortProvider),
    knowledgeBase: ref.watch(loincKnowledgeBaseProvider).value,
    nowProvider: ref.watch(recordsNowProvider),
  ),
);

final reportPlatformCopiesPortProvider = Provider<ReportPlatformCopies?>(
  (ref) => null,
);

final reportDeletionServiceProvider = Provider<ReportDeletionService>(
  (ref) => ReportDeletionService(
    recordRepository: ref.watch(fhirRecordRepositoryPortProvider),
    attachmentStore: ref.watch(attachmentStorePortProvider),
    platformCopies: ref.watch(reportPlatformCopiesPortProvider),
  ),
);

final recordsTimelineEntriesProvider =
    FutureProvider.family<List<RecordTimelineEntry>, String>((
      ref,
      profileId,
    ) async {
      final service = ref.watch(recordsServiceProvider);
      final result = await service.loadTimeline(profileId);
      return result.when(
        success: (entries) => entries,
        failure: (error) => throw error,
      );
    });

class RecordsFilterNotifier extends Notifier<RecordsSearchFilter> {
  RecordsFilterNotifier(this.profileId);

  final String profileId;

  @override
  RecordsSearchFilter build() => const RecordsSearchFilter();

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  void toggleFlaggedOnly() {
    state = state.copyWith(flaggedOnly: !state.flaggedOnly);
  }

  void setSourceType(RecordSourceType? sourceType) {
    if (sourceType == null) {
      state = state.copyWith(clearSourceType: true);
    } else {
      state = state.copyWith(sourceType: sourceType);
    }
  }

  void setDateRange(RecordsDateRange range) {
    state = state.copyWith(dateRange: range, clearCustomDates: true);
  }

  void setCustomDateRange(DateTime start, DateTime end) {
    state = state.copyWith(
      dateRange: RecordsDateRange.custom,
      customStartDate: start,
      customEndDate: end,
    );
  }

  void clearAll() {
    state = const RecordsSearchFilter();
  }
}

final recordsFilterProvider =
    NotifierProvider.family<RecordsFilterNotifier, RecordsSearchFilter, String>(
      RecordsFilterNotifier.new,
    );

final filteredRecordGroupsProvider =
    Provider.family<AsyncValue<List<RecordMonthGroup>>, String>((
      ref,
      profileId,
    ) {
      final entriesAsync = ref.watch(recordsTimelineEntriesProvider(profileId));
      final filter = ref.watch(recordsFilterProvider(profileId));
      final service = ref.watch(recordsServiceProvider);

      return entriesAsync.whenData((entries) {
        final filtered = service.filterEntries(entries, filter);
        return service.groupByMonth(filtered);
      });
    });

final reportDetailProvider =
    FutureProvider.family<
      ReportDetailData?,
      ({String profileId, String reportId})
    >((ref, args) async {
      final service = ref.watch(recordsServiceProvider);
      final result = await service.loadReportDetail(
        profileId: args.profileId,
        reportId: args.reportId,
      );
      return result.when(
        success: (detail) => detail,
        failure: (error) => throw error,
      );
    });
