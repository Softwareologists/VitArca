import 'package:equatable/equatable.dart';
import 'package:vitarca/core/utils/result.dart';

enum ByokProviderType {
  openAiCompatible(
    wireValue: 'openai_compatible',
    displayName: 'OpenAI-Compatible',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini',
    requiresApiKey: true,
  ),
  gemini(
    wireValue: 'gemini',
    displayName: 'Google Gemini',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultModel: 'gemini-2.5-flash',
    requiresApiKey: true,
  ),
  ollama(
    wireValue: 'ollama',
    displayName: 'Local Ollama',
    defaultBaseUrl: 'http://127.0.0.1:11434',
    defaultModel: 'qwen2.5:3b',
    requiresApiKey: false,
  );

  const ByokProviderType({
    required this.wireValue,
    required this.displayName,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.requiresApiKey,
  });

  final String wireValue;
  final String displayName;
  final String defaultBaseUrl;
  final String defaultModel;
  final bool requiresApiKey;

  static ByokProviderType fromWire(String? value) {
    for (final type in ByokProviderType.values) {
      if (type.wireValue == value) return type;
    }
    return ByokProviderType.openAiCompatible;
  }
}

class ByokConfig extends Equatable {
  const ByokConfig({
    required this.isEnabled,
    required this.privacyConsentAccepted,
    required this.provider,
    required this.baseUrl,
    required this.model,
    this.timeout = defaultTimeout,
  });

  const ByokConfig.disabled()
    : isEnabled = false,
      privacyConsentAccepted = false,
      provider = ByokProviderType.openAiCompatible,
      baseUrl = 'https://api.openai.com/v1',
      model = 'gpt-4o-mini',
      timeout = defaultTimeout;

  factory ByokConfig.forProvider(
    ByokProviderType provider, {
    bool isEnabled = false,
    bool privacyConsentAccepted = false,
    String? baseUrl,
    String? model,
    Duration timeout = defaultTimeout,
  }) {
    return ByokConfig(
      isEnabled: isEnabled,
      privacyConsentAccepted: privacyConsentAccepted,
      provider: provider,
      baseUrl: (baseUrl != null && baseUrl.trim().isNotEmpty)
          ? baseUrl.trim()
          : provider.defaultBaseUrl,
      model: (model != null && model.trim().isNotEmpty)
          ? model.trim()
          : provider.defaultModel,
      timeout: timeout,
    );
  }

  static const Duration defaultTimeout = Duration(seconds: 45);

  final bool isEnabled;
  final bool privacyConsentAccepted;
  final ByokProviderType provider;
  final String baseUrl;
  final String model;
  final Duration timeout;

  bool get isOptedIn => isEnabled && privacyConsentAccepted;

  ByokConfig copyWith({
    bool? isEnabled,
    bool? privacyConsentAccepted,
    ByokProviderType? provider,
    String? baseUrl,
    String? model,
    Duration? timeout,
  }) {
    return ByokConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      privacyConsentAccepted:
          privacyConsentAccepted ?? this.privacyConsentAccepted,
      provider: provider ?? this.provider,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      timeout: timeout ?? this.timeout,
    );
  }

  Map<String, Object?> toJson() => {
    'isEnabled': isEnabled,
    'privacyConsentAccepted': privacyConsentAccepted,
    'provider': provider.wireValue,
    'baseUrl': baseUrl,
    'model': model,
    'timeoutMs': timeout.inMilliseconds,
  };

  factory ByokConfig.fromJson(Map<String, Object?> json) {
    final provider = ByokProviderType.fromWire(
      json['provider'] is String ? json['provider']! as String : null,
    );
    final rawBaseUrl = json['baseUrl'] is String
        ? (json['baseUrl']! as String).trim()
        : '';
    final rawModel = json['model'] is String
        ? (json['model']! as String).trim()
        : '';
    final rawTimeoutMs = json['timeoutMs'];
    final timeoutMs = rawTimeoutMs is int
        ? rawTimeoutMs
        : (rawTimeoutMs is num ? rawTimeoutMs.toInt() : null);

    return ByokConfig(
      isEnabled: json['isEnabled'] == true,
      privacyConsentAccepted: json['privacyConsentAccepted'] == true,
      provider: provider,
      baseUrl: rawBaseUrl.isNotEmpty ? rawBaseUrl : provider.defaultBaseUrl,
      model: rawModel.isNotEmpty ? rawModel : provider.defaultModel,
      timeout: timeoutMs != null && timeoutMs > 0
          ? Duration(milliseconds: timeoutMs)
          : defaultTimeout,
    );
  }

  @override
  List<Object?> get props => [
    isEnabled,
    privacyConsentAccepted,
    provider,
    baseUrl,
    model,
    timeout,
  ];
}

class ByokConnectionTestResult extends Equatable {
  const ByokConnectionTestResult({
    required this.provider,
    required this.model,
    required this.endpoint,
    required this.latencyMs,
    this.replyPreview,
  });

  final ByokProviderType provider;
  final String model;
  final String endpoint;
  final int latencyMs;
  final String? replyPreview;

  @override
  List<Object?> get props => [
    provider,
    model,
    endpoint,
    latencyMs,
    replyPreview,
  ];
}

abstract class ByokSettingsRepository {
  bool get hasLoadedConfig;

  bool get isReadyForExtraction;

  Future<Result<ByokConfig>> loadConfig();

  Future<Result<void>> saveConfig(ByokConfig config);

  Future<Result<void>> saveApiKey(ByokProviderType provider, String apiKey);

  Future<Result<String?>> readApiKey(ByokProviderType provider);

  Future<Result<void>> deleteApiKey(ByokProviderType provider);

  Future<Result<bool>> hasApiKey(ByokProviderType provider);
}

abstract class ByokLlmClient {
  Future<Result<String>> generateStructuredJson({
    required ByokConfig config,
    required String? apiKey,
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  });

  Future<Result<ByokConnectionTestResult>> testConnection({
    required ByokConfig config,
    required String? apiKey,
  });
}
