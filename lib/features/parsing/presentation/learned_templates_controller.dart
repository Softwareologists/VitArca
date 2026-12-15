import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';

final layoutTemplateRepositoryPortProvider = Provider<LayoutTemplateRepository>(
  (ref) => throw UnimplementedError(
    'layoutTemplateRepositoryPortProvider must be overridden with a LayoutTemplateRepository.',
  ),
);

class LearnedTemplatesController
    extends AsyncNotifier<List<LearnedLayoutTemplate>> {
  @override
  Future<List<LearnedLayoutTemplate>> build() async {
    return _fetchTemplates();
  }

  Future<List<LearnedLayoutTemplate>> _fetchTemplates() async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final result = await repo.listAll();
    return result.when(
      success: (templates) => templates,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> refresh() async {
    state = const AsyncLoading();
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final result = await repo.listAll();
    return result.when(
      success: (templates) {
        state = AsyncData(templates);
        return const Success(null);
      },
      failure: (error) {
        state = AsyncError(error, StackTrace.current);
        return Failure(error);
      },
    );
  }

  Future<Result<void>> deleteTemplate(String id) async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final deleteResult = await repo.deleteById(id);
    if (deleteResult is Failure<void>) {
      return deleteResult;
    }

    final reloadResult = await repo.listAll();
    return reloadResult.when(
      success: (templates) {
        state = AsyncData(templates);
        return const Success(null);
      },
      failure: Failure.new,
    );
  }

  Future<Result<void>> resetAllTemplates() async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final deleteResult = await repo.deleteAll();
    if (deleteResult is Failure<void>) {
      return deleteResult;
    }

    state = const AsyncData(<LearnedLayoutTemplate>[]);
    return const Success(null);
  }
}

final learnedTemplatesControllerProvider =
    AsyncNotifierProvider<
      LearnedTemplatesController,
      List<LearnedLayoutTemplate>
    >(LearnedTemplatesController.new);
