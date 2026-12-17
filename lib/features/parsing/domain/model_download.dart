import 'package:equatable/equatable.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/local_model_models.dart';

enum ModelDownloadState { none, queued, running, completed, failed }

class ModelDownloadStatus extends Equatable {
  const ModelDownloadStatus({
    required this.modelId,
    required this.state,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.error,
  });

  final String modelId;
  final ModelDownloadState state;
  final int receivedBytes;
  final int totalBytes;
  final String? error;

  @override
  List<Object?> get props => [modelId, state, receivedBytes, totalBytes, error];
}

/// Runs model downloads in the OS background. Implementations download to
/// `partPath` only; hashing and activation stay in Dart.
abstract class ModelDownloadScheduler {
  Future<Result<void>> enqueue(
    LocalModelSpec spec, {
    required String partPath,
    required bool unmeteredOnly,
  });

  /// Cancels a running download and clears any recorded final state.
  Future<Result<void>> cancel(String modelId);

  Future<Result<ModelDownloadStatus>> status(String modelId);

  Stream<ModelDownloadStatus> get updates;
}
