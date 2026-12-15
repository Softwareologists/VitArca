import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';

final layoutTemplateRepositoryPortProvider = Provider<LayoutTemplateRepository>(
  (ref) => throw UnimplementedError(
    'layoutTemplateRepositoryPortProvider must be overridden with a LayoutTemplateRepository.',
  ),
);

class LearnedTemplatesController
    extends AsyncNotifier<List<VendorLayoutTemplates>> {
  @override
  Future<List<VendorLayoutTemplates>> build() async {
    return _fetchVendors();
  }

  Future<List<VendorLayoutTemplates>> _fetchVendors() async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final result = await repo.listAllVendors();
    return result.when(
      success: (vendors) => vendors,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> refresh() async {
    state = const AsyncLoading();
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final result = await repo.listAllVendors();
    return result.when(
      success: (vendors) {
        state = AsyncData(vendors);
        return const Success(null);
      },
      failure: (error) {
        state = AsyncError(error, StackTrace.current);
        return Failure(error);
      },
    );
  }

  Future<Result<void>> deletePageTemplate({
    required String vendorId,
    required String pageLayoutHash,
  }) async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final deleteResult = await repo.deletePageTemplate(
      vendorId: vendorId,
      pageLayoutHash: pageLayoutHash,
    );
    if (deleteResult is Failure<void>) {
      return deleteResult;
    }

    final reloadResult = await repo.listAllVendors();
    return reloadResult.when(
      success: (vendors) {
        state = AsyncData(vendors);
        return const Success(null);
      },
      failure: Failure.new,
    );
  }

  Future<Result<void>> deleteVendor(String vendorId) async {
    final repo = ref.read(layoutTemplateRepositoryPortProvider);
    final deleteResult = await repo.deleteVendor(vendorId);
    if (deleteResult is Failure<void>) {
      return deleteResult;
    }

    final reloadResult = await repo.listAllVendors();
    return reloadResult.when(
      success: (vendors) {
        state = AsyncData(vendors);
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

    state = const AsyncData(<VendorLayoutTemplates>[]);
    return const Success(null);
  }
}

final learnedTemplatesControllerProvider =
    AsyncNotifierProvider<
      LearnedTemplatesController,
      List<VendorLayoutTemplates>
    >(LearnedTemplatesController.new);
