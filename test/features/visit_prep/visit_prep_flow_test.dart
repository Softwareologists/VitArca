import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:path/path.dart' as p;
import 'package:vitarca/app/app.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/core/fhir/drift_fhir_record_repository.dart';
import 'package:vitarca/core/fhir/fhir_provenance.dart';
import 'package:vitarca/core/fhir/fhir_resources.dart';
import 'package:vitarca/core/fhir/fhir_types.dart';
import 'package:vitarca/core/normalization/metric_normalizer.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/core/storage/attachment_blob_store.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:vitarca/features/explanations/domain/facts_document.dart';
import 'package:vitarca/features/insights/presentation/insights_controller.dart';
import 'package:vitarca/features/parsing/data/drift_layout_template_repository.dart';
import 'package:vitarca/features/parsing/presentation/learned_templates_controller.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_share_port.dart';
import 'package:vitarca/features/profiles/data/drift_profile_repository.dart';
import 'package:vitarca/features/profiles/domain/profile_models.dart';
import 'package:vitarca/features/profiles/domain/profile_service.dart';
import 'package:vitarca/features/profiles/presentation/profiles_controller.dart';
import 'package:vitarca/features/visit_prep/data/drift_visit_prep_repository.dart';
import 'package:vitarca/features/visit_prep/data/pw_visit_pdf_renderer.dart';
import 'package:vitarca/features/visit_prep/domain/visit_prep_models.dart';
import 'package:vitarca/features/visit_prep/presentation/visit_prep_controller.dart';

import '../../support/explanation_overrides.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

/// The words of every text run in a PDF, in drawing order.
String pdfWords(Uint8List bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  final words = <String>[];
  for (final stream in RegExp(r'stream\r?\n').allMatches(raw)) {
    final end = raw.indexOf('endstream', stream.end);
    if (end < 0) continue;
    var slice = bytes.sublist(stream.end, end);
    while (slice.isNotEmpty && (slice.last == 10 || slice.last == 13)) {
      slice = slice.sublist(0, slice.length - 1);
    }
    final String content;
    try {
      content = latin1.decode(zlib.decode(slice), allowInvalid: true);
    } on FormatException {
      continue;
    }
    for (final run in RegExp(
      r'\[\(((?:\\.|[^\\)])*)\)\]TJ',
    ).allMatches(content)) {
      words.add(run[1]!.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!));
    }
  }
  return words.join(' ');
}

const String _secretNote = 'Secret-note-42 about my sleep';

class _CapturingShare implements PdfSharePort {
  final List<Uint8List> exported = [];
  final List<Uint8List> shared = [];

  @override
  Future<Result<String?>> savePdf({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    exported.add(bytes);
    return const Success('/tmp/visit.pdf');
  }

  @override
  Future<Result<bool>> sharePdf({
    required String fileName,
    required Uint8List bytes,
    String? subject,
  }) async {
    shared.add(bytes);
    return const Success(true);
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftVisitPrepRepository visitRepo;
  late _CapturingShare share;
  late String profileId;
  var seq = 0;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_visit_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'visit_ui.db')),
        passphrase: 'visit-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    blobStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    visitRepo = DriftVisitPrepRepository(db);
    share = _CapturingShare();
    final snapshot =
        (await ProfileService(
                  repository: profileRepo,
                  nowProvider: () => DateTime.utc(2026, 12, 15),
                ).createProfile(const ProfileInput(displayName: 'Aarav Sharma'))
                as Success<ProfilesSnapshot>)
            .value;
    profileId = snapshot.profiles.single.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<void> lab(
    String name,
    DateTime date,
    double value,
    String unit, {
    required double low,
    required double high,
  }) => fhirRepo.saveStandaloneObservation(
    FhirObservation(
      id: 'lab-${seq++}',
      patientId: profileId,
      code: FhirCodeableConcept(text: name),
      effectiveDateTime: date,
      valueQuantity: FhirQuantity(value: value, unit: unit),
      referenceRange: [
        FhirReferenceRange(
          low: FhirQuantity(value: low, unit: unit),
          high: FhirQuantity(value: high, unit: unit),
        ),
      ],
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      ),
    ),
  );

  Future<void> seedLabs() async {
    await lab(
      'Hemoglobin',
      DateTime(2026, 6, 14),
      12.4,
      'g/dL',
      low: 12,
      high: 16,
    );
    await lab(
      'Hemoglobin',
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    await lab('Ferritin', DateTime(2026, 7, 1), 8, 'ng/mL', low: 15, high: 150);
  }

  Widget buildApp() {
    final List<Override> overrides = [
      visitFactsBuilderPortProvider.overrideWith((ref) async {
        return FactsDocumentBuilder(
          recordRepository: fhirRepo,
          insights: ref.watch(healthInsightsServicePortProvider),
          knowledge: await AssetLabTestKnowledgeRepository.load(rootBundle),
          formatter: ref.watch(metricDisplayFormatterProvider),
          preferences: ref.watch(effectiveUnitPreferencesProvider),
        );
      }),
      visitPrepRepositoryPortProvider.overrideWithValue(visitRepo),
      visitPdfRendererPortProvider.overrideWithValue(
        const PwVisitPdfRenderer(),
      ),
      visitPrepNowProvider.overrideWithValue(() => DateTime(2026, 12, 15)),
      visitPdfSharePortProvider.overrideWithValue(share),
      profileRepositoryPortProvider.overrideWithValue(profileRepo),
      fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
      layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
    ];
    return VitArcaProviderScope(
      overrides: overrides,
      child: const VitArcaApp(),
    );
  }

  void useTallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openVisit(WidgetTester tester) async {
    await tester.tap(find.text('Prepare for a visit'));
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    useTallPhone(tester);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openVisit(tester);
  }

  const hemoglobinQuestion =
      'My hemoglobin went from 12.4 g/dL on 14 Jun 2026 to 11.2 g/dL on '
      '12 Nov 2026. Is this drop of any concern?';
  const ferritinQuestion =
      'My ferritin was flagged low on 1 Jul 2026 and hasn\'t been retested '
      'since. Is it time to recheck it?';

  Finder row(String questionId) => find.byKey(ValueKey('question_$questionId'));

  bool included(WidgetTester tester, String questionId) {
    final value = tester.getSemantics(row(questionId)).value;
    expect(value, anyOf('Included in PDF', 'Left out of PDF'));
    return value == 'Included in PDF';
  }

  Future<void> editQuestionText(
    WidgetTester tester,
    String questionId,
    String text,
  ) async {
    await tester.longPress(row(questionId));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(ValueKey('question_text_$questionId')),
      text,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'first visit defaults to the last 6 months and lists template questions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await saveHomeReading(
        fhirRepo,
        profileId,
        'body_weight',
        DateTime(2026, 11, 12, 7),
        70,
      );
      await start(tester);

      expect(find.text('Prepare for a visit'), findsOneWidget);
      expect(
        find.text('Covers 15 Jun 2026 – today (the last 6 months)'),
        findsOneWidget,
      );
      expect(find.text(hemoglobinQuestion), findsOneWidget);
      final hemoglobinId = 'labChange:718-7:12 Nov 2026';
      expect(included(tester, hemoglobinId), isTrue);
      expect(find.text('What changed'), findsOneWidget);
      expect(find.text('12.4 → 11.2 g/dL'), findsOneWidget);
      expect(find.text('14 Jun → 12 Nov 2026'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsWidgets);
      expect(find.textContaining('Weight near'), findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('the next visit starts where the last saved one ended', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);

    await tester.tap(find.byKey(const ValueKey('visit_date_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '06/14/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Visit 14 Jun 2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('visit_save_button')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await openVisit(tester);

    expect(
      find.text('Covers 14 Jun 2026 – today (since your last prepared visit)'),
      findsOneWidget,
    );
    expect(find.text('Visit on 14 Jun 2026'), findsOneWidget);
  });

  testWidgets(
    'crossed-off questions stay out of the PDF and the PDF has no summary',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await start(tester);
      await tester.pumpAndSettle();

      const ferritinId = 'notRetested:custom:ferritin';
      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isFalse);
      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isTrue);
      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('add_question_field')),
        'Own question about my knee',
      );
      await tester.tap(find.byKey(const ValueKey('add_question_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('visit_notes_field')),
        _secretNote,
      );
      await tester.tap(find.byKey(const ValueKey('visit_period_change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      final count = fields.evaluate().length;
      await tester.enterText(fields.at(count - 2), '06/15/2026');
      await tester.enterText(fields.at(count - 1), '12/01/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('visit_share_button')));
      await tester.pumpAndSettle();
      expect(share.shared, hasLength(1));

      final text = pdfWords(share.exported.single);
      expect(text, contains(hemoglobinQuestion));
      expect(text, isNot(contains('My ferritin was flagged low')));
      expect(text, contains('Own question about my knee'));
      expect(pdfWords(share.shared.single), contains(hemoglobinQuestion));
      expect(text, contains(_secretNote));
      expect(text, isNot(contains('Summary')));

      final saved = (await visitRepo.listForProfile(
        profileId,
      ) as Success<List<VisitPrep>>).value.single;
      expect(saved.notes, _secretNote);
      expect(
        {for (final q in saved.questions) q.text: q.selected},
        {
          hemoglobinQuestion: true,
          ferritinQuestion: false,
          'Own question about my knee': true,
        },
      );
      semantics.dispose();
    },
  );

  testWidgets('between visits shows only metrics with data', (tester) async {
    for (final day in [1, 2, 3]) {
      await saveHomeReading(
        fhirRepo,
        profileId,
        'blood_pressure_systolic',
        DateTime(2026, 11, day, 8),
        120.0 + day,
      );
    }
    await start(tester);

    expect(find.text('Between visits'), findsOneWidget);
    expect(find.text('Systolic blood pressure'), findsOneWidget);
    expect(find.text('122 mmHg'), findsOneWidget);
    expect(find.textContaining('mm[Hg]'), findsNothing);
    expect(find.textContaining('Steps'), findsNothing);
    expect(find.textContaining('Unable'), findsNothing);
    expect(find.text('What changed'), findsNothing);
  });

  testWidgets(
    'a period change keeps the user\'s questions and a saved visit reopens with them and its notes',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await start(tester);
      const edited = 'My hemoglobin worries me. Is it a concern?';

      await editQuestionText(tester, 'labChange:718-7:12 Nov 2026', edited);
      await tester.tap(row('notRetested:custom:ferritin'));
      await tester.enterText(
        find.byKey(const ValueKey('add_question_field')),
        'Own question',
      );
      await tester.tap(find.byKey(const ValueKey('add_question_button')));
      await tester.enterText(
        find.byKey(const ValueKey('visit_notes_field')),
        _secretNote,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('visit_period_change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      final count = fields.evaluate().length;
      await tester.enterText(fields.at(count - 2), '06/15/2026');
      await tester.enterText(fields.at(count - 1), '11/20/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Covers 15 Jun 2026 – 20 Nov 2026'), findsOneWidget);
      void expectKept() {
        expect(find.text(edited), findsOneWidget);
        expect(included(tester, 'notRetested:custom:ferritin'), isFalse);
        expect(find.text('Own question'), findsOneWidget);
      }

      expectKept();
      await tester.tap(find.byKey(const ValueKey('visit_save_button')));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      await openVisit(tester);
      expect(find.text(hemoglobinQuestion), findsOneWidget);
      await tester.tap(find.textContaining('Visit on 15 Dec 2026'));
      await tester.pumpAndSettle();

      expectKept();
      expect(find.text(_secretNote), findsOneWidget);
      expect(find.text('Covers 15 Jun 2026 – 20 Nov 2026'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('editing a question by long press changes what the PDF holds', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);
    const edited = 'My hemoglobin worries me. Is it a concern?';

    await editQuestionText(tester, 'labChange:718-7:12 Nov 2026', edited);
    expect(find.text(edited), findsOneWidget);
    expect(find.text(hemoglobinQuestion), findsNothing);
    await tester.tap(find.byKey(const ValueKey('visit_export_button')));
    await tester.pumpAndSettle();

    final text = pdfWords(share.exported.single);
    expect(text, contains(edited));
    expect(text, isNot(contains(hemoglobinQuestion)));
  });

  testWidgets(
    'what changed lists out-of-range tests before normal ones, on screen and in the PDF',
    (tester) async {
      await lab(
        'Glucose',
        DateTime(2026, 6, 1),
        90,
        'mg/dL',
        low: 70,
        high: 100,
      );
      await lab(
        'Glucose',
        DateTime(2026, 11, 20),
        95,
        'mg/dL',
        low: 70,
        high: 100,
      );
      await seedLabs();
      await start(tester);

      final glucose = tester.getTopLeft(find.textContaining('Glucose')).dy;
      final hemoglobin = tester.getTopLeft(find.text('Hemoglobin')).dy;
      expect(hemoglobin, lessThan(glucose));

      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();
      final text = pdfWords(share.exported.single);
      expect(text.indexOf('Hemoglobin'), isNonNegative);
      expect(text.indexOf('Hemoglobin'), lessThan(text.indexOf('Glucose')));
    },
  );

  testWidgets('a metric with one value every day says so', (tester) async {
    for (final day in [1, 2, 3]) {
      await saveHomeReading(
        fhirRepo,
        profileId,
        'blood_pressure_systolic',
        DateTime(2026, 11, day, 8),
        120,
      );
    }
    await start(tester);

    expect(find.text('Same every day · 3 days'), findsOneWidget);
  });
}
