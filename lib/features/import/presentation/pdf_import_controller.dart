import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/domain/report_import_workflow_service.dart';
import 'package:vitarca/features/ingestion/domain/pdf_document_models.dart';
import 'package:vitarca/features/ingestion/domain/pdf_file_picker.dart';
import 'package:vitarca/features/parsing/domain/parsed_report_draft.dart';

final pdfFilePickerPortProvider = Provider<PdfFilePicker>(
  (ref) => throw UnimplementedError(
    'pdfFilePickerPortProvider must be overridden with a PdfFilePicker.',
  ),
);

final reportImportWorkflowServicePortProvider =
    Provider<ReportImportWorkflowService>(
      (ref) => throw UnimplementedError(
        'reportImportWorkflowServicePortProvider must be overridden with a ReportImportWorkflowService.',
      ),
    );

enum PdfImportStage { idle, picking, extracting, reviewing, saving, error }

class PdfImportState extends Equatable {
  const PdfImportState({
    this.stage = PdfImportStage.idle,
    this.statusMessage,
    this.errorMessage,
    this.fileName,
    this.pdfBytes,
    this.document,
    this.draft,
    this.retainPdf = true,
    this.filterLowConfidenceOnly = false,
    this.nextManualIdCounter = 1,
  });

  factory PdfImportState.initial() => const PdfImportState();

  final PdfImportStage stage;
  final String? statusMessage;
  final String? errorMessage;
  final String? fileName;
  final Uint8List? pdfBytes;
  final IngestedPdfDocument? document;
  final ParsedReportDraft? draft;
  final bool retainPdf;
  final bool filterLowConfidenceOnly;
  final int nextManualIdCounter;

  int get reviewCount {
    final current = draft;
    if (current == null) return 0;
    return current.observations.where(observationNeedsAttention).length;
  }

  bool get canStartManualEntry => document != null && pdfBytes != null;

  bool get canSave =>
      stage == PdfImportStage.reviewing &&
      draft != null &&
      draft!.reportTitle.trim().isNotEmpty &&
      draft!.observations.isNotEmpty;

  PdfImportState copyWith({
    PdfImportStage? stage,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    String? fileName,
    bool clearFileName = false,
    Uint8List? pdfBytes,
    bool clearPdfBytes = false,
    IngestedPdfDocument? document,
    bool clearDocument = false,
    ParsedReportDraft? draft,
    bool clearDraft = false,
    bool? retainPdf,
    bool? filterLowConfidenceOnly,
    int? nextManualIdCounter,
  }) {
    return PdfImportState(
      stage: stage ?? this.stage,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      fileName: clearFileName ? null : (fileName ?? this.fileName),
      pdfBytes: clearPdfBytes ? null : (pdfBytes ?? this.pdfBytes),
      document: clearDocument ? null : (document ?? this.document),
      draft: clearDraft ? null : (draft ?? this.draft),
      retainPdf: retainPdf ?? this.retainPdf,
      filterLowConfidenceOnly:
          filterLowConfidenceOnly ?? this.filterLowConfidenceOnly,
      nextManualIdCounter: nextManualIdCounter ?? this.nextManualIdCounter,
    );
  }

  @override
  List<Object?> get props => [
    stage,
    statusMessage,
    errorMessage,
    fileName,
    pdfBytes,
    document,
    draft,
    retainPdf,
    filterLowConfidenceOnly,
    nextManualIdCounter,
  ];
}

class PdfImportController extends Notifier<PdfImportState> {
  bool _disposed = false;

  @override
  PdfImportState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return PdfImportState.initial();
  }

  Future<bool> pickAndExtract() async {
    state = PdfImportState.initial().copyWith(
      stage: PdfImportStage.picking,
      statusMessage: 'Opening file picker...',
    );

    final picker = ref.read(pdfFilePickerPortProvider);
    final pickedResult = await picker.pickPdf();
    if (_disposed) return false;
    if (pickedResult is Failure<PickedPdfFile?>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        errorMessage: pickedResult.error.message,
      );
      return true;
    }

    final picked = (pickedResult as Success<PickedPdfFile?>).value;
    if (picked == null) {
      state = PdfImportState.initial();
      return false;
    }

    state = state.copyWith(
      stage: PdfImportStage.extracting,
      fileName: picked.fileName,
      pdfBytes: picked.bytes,
      statusMessage: 'Reading PDF pages...',
      clearErrorMessage: true,
    );

    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final inspectedResult = await workflow.inspectDocument(picked);
    if (_disposed) return false;
    if (inspectedResult
        is Failure<({IngestedPdfDocument document, bool defaultRetainPdf})>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        clearDocument: true,
        clearDraft: true,
        errorMessage: inspectedResult.error.message,
      );
      return true;
    }

    final inspected =
        (inspectedResult
                as Success<
                  ({IngestedPdfDocument document, bool defaultRetainPdf})
                >)
            .value;

    state = state.copyWith(
      document: inspected.document,
      retainPdf: inspected.defaultRetainPdf,
      statusMessage:
          inspected.document.hasScannedPages && workflow.canReadScannedPages
          ? 'Reading scanned pages & extracting lab results...'
          : 'Extracting lab results...',
    );

    final extractedResult = await workflow.runExtraction(
      document: inspected.document,
      pdfBytes: picked.bytes,
    );
    if (_disposed) return false;
    if (extractedResult
        is Failure<({IngestedPdfDocument document, ParsedReportDraft draft})>) {
      state = state.copyWith(
        stage: PdfImportStage.error,
        clearStatusMessage: true,
        clearDraft: true,
        errorMessage: extractedResult.error.message,
      );
      return true;
    }

    final extracted =
        (extractedResult
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;

    state = state.copyWith(
      stage: PdfImportStage.reviewing,
      document: extracted.document,
      draft: extracted.draft,
      filterLowConfidenceOnly: false,
      clearStatusMessage: true,
      clearErrorMessage: true,
    );
    return true;
  }

  void startManualEntry() {
    final doc = state.document;
    if (doc == null || state.pdfBytes == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final manualDraft = workflow.createManualDraft(
      doc,
      warnings: state.errorMessage == null
          ? const []
          : doc.hasScannedPages && !workflow.canReadScannedPages
          ? const [ReportImportWorkflowService.scannedPagesUnreadableWarning]
          : const [
              'Automatic extraction could not read results automatically.',
            ],
    );
    state = state.copyWith(
      stage: PdfImportStage.reviewing,
      draft: manualDraft,
      filterLowConfidenceOnly: false,
      clearStatusMessage: true,
      clearErrorMessage: true,
    );
  }

  void updateReportTitle(String title) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(draft: current.copyWith(reportTitle: title));
  }

  void updateVendorName(String vendor) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(draft: current.copyWith(vendorName: vendor));
  }

  void updateReportDate(DateTime? date) {
    final current = state.draft;
    if (current == null) return;
    state = state.copyWith(
      draft: date == null
          ? current.copyWith(clearReportDate: true)
          : current.copyWith(reportDate: date),
    );
  }

  void updateObservation(String id, ObservationEditInput input) {
    final current = state.draft;
    if (current == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final updated = [
      for (final obs in current.observations)
        if (obs.id == id)
          workflow.applyUserEdit(input: input, existing: obs, id: id)
        else
          obs,
    ];
    state = state.copyWith(draft: current.copyWith(observations: updated));
  }

  /// Marks a flagged entry as checked by the user without changing its value,
  /// and returns the entry as it was, for undo. Entries with no value cannot
  /// be approved; then nothing changes and null is returned.
  ExtractedObservationDraft? approveObservation(String id) {
    final current = state.draft;
    if (current == null) return null;
    final previous = current.observations.where((o) => o.id == id).firstOrNull;
    if (previous == null || !previous.hasValue) return null;
    _replaceObservation(
      current,
      previous.copyWith(
        userConfirmed: true,
        needsReview: false,
        reviewReasons: const [],
      ),
    );
    return previous;
  }

  /// Puts back an entry as returned by [approveObservation].
  void restoreObservation(ExtractedObservationDraft previous) {
    final current = state.draft;
    if (current == null) return;
    _replaceObservation(current, previous);
  }

  void _replaceObservation(
    ParsedReportDraft current,
    ExtractedObservationDraft replacement,
  ) {
    final updated = [
      for (final obs in current.observations)
        if (obs.id == replacement.id) replacement else obs,
    ];
    state = state.copyWith(draft: current.copyWith(observations: updated));
  }

  void addObservation(ObservationEditInput input) {
    final current = state.draft;
    if (current == null) return;
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final id = 'manual-obs-${state.nextManualIdCounter}';
    final created = workflow.applyUserEdit(input: input, id: id);
    state = state.copyWith(
      draft: current.copyWith(observations: [...current.observations, created]),
      nextManualIdCounter: state.nextManualIdCounter + 1,
    );
  }

  ({ExtractedObservationDraft removed, int index})? removeObservation(
    String id,
  ) {
    final current = state.draft;
    if (current == null) return null;
    final index = current.observations.indexWhere((o) => o.id == id);
    if (index < 0) return null;
    final removed = current.observations[index];
    final nextList = List<ExtractedObservationDraft>.from(current.observations)
      ..removeAt(index);
    state = state.copyWith(draft: current.copyWith(observations: nextList));
    return (removed: removed, index: index);
  }

  void insertObservationAt(int index, ExtractedObservationDraft obs) {
    final current = state.draft;
    if (current == null) return;
    final nextList = List<ExtractedObservationDraft>.from(current.observations);
    final safeIndex = index.clamp(0, nextList.length);
    nextList.insert(safeIndex, obs);
    state = state.copyWith(draft: current.copyWith(observations: nextList));
  }

  void setRetainPdf(bool value) {
    state = state.copyWith(retainPdf: value);
  }

  void setFilterLowConfidenceOnly(bool value) {
    state = state.copyWith(filterLowConfidenceOnly: value);
  }

  ObservationInterpretation? evaluateInterpretation(
    ExtractedObservationDraft obs,
  ) {
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    return workflow.evaluateObservationInterpretation(obs);
  }

  Future<Result<RenderedPagePreview>> renderSourcePage(int pageNumber) async {
    final bytes = state.pdfBytes;
    if (bytes == null) {
      return const Failure(ValidationFailure('No PDF loaded for preview.'));
    }
    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    return workflow.renderSourcePage(pdfBytes: bytes, pageNumber: pageNumber);
  }

  Future<Result<CommittedReportImport>> commit({
    required String patientId,
  }) async {
    final currentDraft = state.draft;
    final bytes = state.pdfBytes;
    final doc = state.document;
    if (currentDraft == null || bytes == null || doc == null) {
      return const Failure(
        ValidationFailure('No extracted report is ready to save.'),
      );
    }

    state = state.copyWith(
      stage: PdfImportStage.saving,
      statusMessage: 'Saving lab report...',
      clearErrorMessage: true,
    );

    final workflow = ref.read(reportImportWorkflowServicePortProvider);
    final result = await workflow.commitReviewedImport(
      patientId: patientId,
      pdfBytes: bytes,
      document: doc,
      reviewedDraft: currentDraft,
      retainPdf: state.retainPdf,
      learnLayoutTemplate: true,
    );
    if (_disposed) return result;

    if (result is Failure<CommittedReportImport>) {
      state = state.copyWith(
        stage: PdfImportStage.reviewing,
        clearStatusMessage: true,
      );
      return result;
    }

    state = PdfImportState.initial();
    return result;
  }

  void discard() {
    state = PdfImportState.initial();
  }
}

final pdfImportControllerProvider =
    NotifierProvider.autoDispose<PdfImportController, PdfImportState>(
      PdfImportController.new,
    );
