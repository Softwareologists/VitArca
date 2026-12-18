import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/storage/storage_providers.dart';
import 'package:vitarca/features/visit_prep/data/drift_visit_prep_repository.dart';
import 'package:vitarca/features/visit_prep/data/pw_visit_pdf_renderer.dart';
import 'package:vitarca/features/visit_prep/domain/visit_prep_models.dart';

final visitPrepRepositoryProvider = Provider<VisitPrepRepository>(
  (ref) => DriftVisitPrepRepository(ref.watch(appDatabaseProvider)),
);

final visitPdfRendererProvider = Provider<VisitPdfRenderer>(
  (ref) => const PwVisitPdfRenderer(),
);
