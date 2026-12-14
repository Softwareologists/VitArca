import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

enum ModelRamTier { ultraLight, lightweight, balanced, highCapacity, flagship }

enum ModelModality { textOnly, visionLanguage }

class LocalModelSpec extends Equatable {
  const LocalModelSpec({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.downloadUrl,
    required this.expectedSizeBytes,
    required this.sha256,
    required this.minRamMb,
    required this.tier,
    this.minAvailableRamMb = 0,
    this.minFreeStorageMb = 1024,
    this.estimatedPeakRamMb = 0,
    this.modality = ModelModality.textOnly,
    this.quantization = 'Q4_K_M',
    this.recommendedTemperature = 0.0,
    this.qualityRank = 0,
  });

  final String id;
  final String displayName;
  final String fileName;
  final String downloadUrl;
  final int expectedSizeBytes;
  final String sha256;
  final int minRamMb;
  final ModelRamTier tier;
  final int minAvailableRamMb;
  final int minFreeStorageMb;
  final int estimatedPeakRamMb;
  final ModelModality modality;
  final String quantization;
  final double recommendedTemperature;
  final int qualityRank;

  @override
  List<Object?> get props => [
    id,
    displayName,
    fileName,
    downloadUrl,
    expectedSizeBytes,
    sha256,
    minRamMb,
    tier,
    minAvailableRamMb,
    minFreeStorageMb,
    estimatedPeakRamMb,
    modality,
    quantization,
    recommendedTemperature,
    qualityRank,
  ];
}

class LocalModelCatalog {
  static const List<LocalModelSpec> builtIn = [
    LocalModelSpec(
      id: 'nuextract_tiny_0_5b_q4',
      displayName: 'NuExtract 1.5 Tiny 0.5B (Q4_K_M)',
      fileName: 'NuExtract-1.5-tiny.Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/QuantFactory/NuExtract-1.5-tiny-GGUF/resolve/main/NuExtract-1.5-tiny.Q4_K_M.gguf',
      expectedSizeBytes: 491400416,
      sha256:
          '8b8b036a90260d96c942a1aee38cd869545b91a147a50e02f09772380bd5186a',
      minRamMb: 2048,
      minAvailableRamMb: 768,
      minFreeStorageMb: 1024,
      estimatedPeakRamMb: 400,
      tier: ModelRamTier.ultraLight,
      modality: ModelModality.textOnly,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 10,
    ),
    LocalModelSpec(
      id: 'smoldocling_256m_q4',
      displayName: 'SmolDocling 256M Vision (i1-Q4_K_S)',
      fileName: 'SmolDocling-256M-preview.i1-Q4_K_S.gguf',
      downloadUrl: 'https://huggingface.co/mradermacher/SmolDocling-256M-preview-i1-GGUF/resolve/main/SmolDocling-256M-preview.i1-Q4_K_S.gguf',
      expectedSizeBytes: 121637504,
      sha256:
          'fefb2871ddc0116fb039b9e3dccf6b752f8e2fc2d7efad7e5f4a200e6a1aad6f',
      minRamMb: 3072,
      minAvailableRamMb: 1024,
      minFreeStorageMb: 1024,
      estimatedPeakRamMb: 900,
      tier: ModelRamTier.lightweight,
      modality: ModelModality.visionLanguage,
      quantization: 'i1-Q4_K_S',
      recommendedTemperature: 0.0,
      qualityRank: 15,
    ),
    LocalModelSpec(
      id: 'qwen2_5_1_5b_q4',
      displayName: 'Qwen 2.5 1.5B Instruct (Q4_K_M)',
      fileName: 'qwen2.5-1.5b-instruct-q4_k_m.gguf',
      downloadUrl: 'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf',
      expectedSizeBytes: 1117320736,
      sha256:
          '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e',
      minRamMb: 4096,
      minAvailableRamMb: 1600,
      minFreeStorageMb: 2048,
      estimatedPeakRamMb: 1400,
      tier: ModelRamTier.lightweight,
      modality: ModelModality.textOnly,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 20,
    ),
    LocalModelSpec(
      id: 'nuextract_1_5_3_8b_q4',
      displayName: 'NuExtract 1.5 3.8B (Q4_K_M)',
      fileName: 'NuExtract-v1.5-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/NuExtract-v1.5-GGUF/resolve/main/NuExtract-v1.5-Q4_K_M.gguf',
      expectedSizeBytes: 2393232800,
      sha256:
          '0db8d385745db71a5760feefa81dc1e99b38e3d243d0a5cced12a499e0ec6457',
      minRamMb: 6144,
      minAvailableRamMb: 3000,
      minFreeStorageMb: 4096,
      estimatedPeakRamMb: 4460,
      tier: ModelRamTier.balanced,
      modality: ModelModality.textOnly,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 25,
    ),
    LocalModelSpec(
      id: 'phi4_mini_3_8b_q4',
      displayName: 'Phi-4 Mini Instruct 3.8B (Q4_K_M)',
      fileName: 'microsoft_Phi-4-mini-instruct-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/microsoft_Phi-4-mini-instruct-GGUF/resolve/main/microsoft_Phi-4-mini-instruct-Q4_K_M.gguf',
      expectedSizeBytes: 2491874688,
      sha256:
          '01999f17c39cc3074afae5e9c539bc82d45f2dd7faa3917c66cbef76fce8c0c2',
      minRamMb: 6144,
      minAvailableRamMb: 3200,
      minFreeStorageMb: 4096,
      estimatedPeakRamMb: 3730,
      tier: ModelRamTier.balanced,
      modality: ModelModality.textOnly,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 35,
    ),
    LocalModelSpec(
      id: 'qwen2_5_3b_q4',
      displayName: 'Qwen 2.5 3B Instruct (Q4_K_M)',
      fileName: 'qwen2.5-3b-instruct-q4_k_m.gguf',
      downloadUrl: 'https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf',
      expectedSizeBytes: 2104932768,
      sha256:
          '626b4a6678b86442240e33df819e00132d3ba7dddfe1cdc4fbb18e0a9615c62d',
      minRamMb: 6144,
      minAvailableRamMb: 2800,
      minFreeStorageMb: 3584,
      estimatedPeakRamMb: 2150,
      tier: ModelRamTier.highCapacity,
      modality: ModelModality.textOnly,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 40,
    ),
    LocalModelSpec(
      id: 'gemma_3n_e4b_q4',
      displayName: 'Gemma 3n E4B Multimodal (Q4_K_M)',
      fileName: 'gemma-3n-E4B-it-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/unsloth/gemma-3n-E4B-it-GGUF/resolve/main/gemma-3n-E4B-it-Q4_K_M.gguf',
      expectedSizeBytes: 4539054208,
      sha256:
          '43b489bb77a81bda85180e7c490d40ad7f1d5c2ce654c9b05e15e104bd3c777e',
      minRamMb: 8192,
      minAvailableRamMb: 4600,
      minFreeStorageMb: 6144,
      estimatedPeakRamMb: 3011,
      tier: ModelRamTier.flagship,
      modality: ModelModality.visionLanguage,
      quantization: 'Q4_K_M',
      recommendedTemperature: 0.0,
      qualityRank: 50,
    ),
  ];
}

class DeviceRamAdvisor {
  static LocalModelSpec? recommendModel(
    int totalRamMb, {
    List<LocalModelSpec>? catalog,
  }) {
    final models = [...(catalog ?? LocalModelCatalog.builtIn)]
      ..sort((a, b) {
        final rankCompare = b.qualityRank.compareTo(a.qualityRank);
        if (rankCompare != 0) return rankCompare;
        return b.minRamMb.compareTo(a.minRamMb);
      });
    for (final spec in models) {
      if (totalRamMb >= spec.minRamMb) {
        return spec;
      }
    }
    return null;
  }
}

class LocalModelInstallResult extends Equatable {
  const LocalModelInstallResult({
    required this.modelId,
    required this.filePath,
    required this.verifiedBytes,
    required this.sha256,
  });

  final String modelId;
  final String filePath;
  final int verifiedBytes;
  final String sha256;

  @override
  List<Object?> get props => [modelId, filePath, verifiedBytes, sha256];
}

abstract class LocalModelManager {
  List<LocalModelSpec> get catalog;

  Future<Result<String?>> getActiveModelId();

  Future<Result<void>> setActiveModelId(String? modelId);

  Future<Result<String?>> getInstalledModelPath(String modelId);

  Future<Result<LocalModelInstallResult>> downloadAndVerify({
    required LocalModelSpec spec,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  });

  Future<Result<bool>> deleteModel(String modelId);
}
