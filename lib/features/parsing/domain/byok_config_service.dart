import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/domain/byok_models.dart';

class ByokConfigService {
  const ByokConfigService({
    required this.settingsRepository,
    required this.client,
  });

  final ByokSettingsRepository settingsRepository;
  final ByokLlmClient client;

  static ValidationFailure? validateConfig(
    ByokConfig config, {
    String? apiKey,
    bool requireEnabled = false,
    bool requirePrivacyConsent = false,
  }) {
    if (requirePrivacyConsent && !config.privacyConsentAccepted) {
      return const ValidationFailure(
        'Explicit privacy opt-in is required before using BYOK extraction.',
      );
    }
    if (requireEnabled && !config.isEnabled) {
      return const ValidationFailure('BYOK extraction is disabled.');
    }

    final trimmedUrl = config.baseUrl.trim();
    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.trim().isEmpty) {
      return const ValidationFailure(
        'BYOK base URL must be a valid http or https endpoint.',
      );
    }

    if (config.model.trim().isEmpty) {
      return const ValidationFailure('BYOK model name cannot be empty.');
    }

    final timeoutMs = config.timeout.inMilliseconds;
    if (timeoutMs < 50 || timeoutMs > 300000) {
      return const ValidationFailure(
        'BYOK timeout must be between 50 ms and 300000 ms.',
      );
    }

    if (config.provider.requiresApiKey &&
        (apiKey == null || apiKey.trim().isEmpty)) {
      return ValidationFailure(
        'An API key is required for ${config.provider.displayName}.',
      );
    }

    return null;
  }

  Future<Result<ByokConfig>> loadConfig() => settingsRepository.loadConfig();

  Future<Result<void>> saveConfig(
    ByokConfig config, {
    String? apiKey,
    bool clearApiKey = false,
  }) async {
    if (config.isEnabled && !config.privacyConsentAccepted) {
      return const Failure(
        ValidationFailure(
          'Explicit privacy opt-in is required before enabling BYOK extraction.',
        ),
      );
    }

    String? effectiveKey;
    if (clearApiKey) {
      effectiveKey = null;
    } else if (apiKey != null) {
      final trimmed = apiKey.trim();
      effectiveKey = trimmed.isEmpty ? null : trimmed;
    } else {
      final stored = await settingsRepository.readApiKey(config.provider);
      if (stored is Failure<String?>) {
        return Failure(stored.error);
      }
      effectiveKey = (stored as Success<String?>).value;
    }

    if (config.isEnabled) {
      final validationError = validateConfig(
        config,
        apiKey: effectiveKey,
        requireEnabled: true,
        requirePrivacyConsent: true,
      );
      if (validationError != null) {
        return Failure(validationError);
      }
    }

    if (clearApiKey || (apiKey != null && apiKey.trim().isEmpty)) {
      final deleted = await settingsRepository.deleteApiKey(config.provider);
      if (deleted is Failure<void>) {
        return deleted;
      }
    } else if (apiKey != null && apiKey.trim().isNotEmpty) {
      final savedKey = await settingsRepository.saveApiKey(
        config.provider,
        apiKey.trim(),
      );
      if (savedKey is Failure<void>) {
        return savedKey;
      }
    }

    return settingsRepository.saveConfig(config);
  }

  Future<Result<ByokConnectionTestResult>> testConnection({
    ByokConfig? configOverride,
    String? apiKeyOverride,
  }) async {
    final ByokConfig config;
    if (configOverride != null) {
      config = configOverride;
    } else {
      final loaded = await settingsRepository.loadConfig();
      if (loaded is Failure<ByokConfig>) {
        return Failure(loaded.error);
      }
      config = (loaded as Success<ByokConfig>).value;
    }

    final String? apiKey;
    if (apiKeyOverride != null) {
      final trimmed = apiKeyOverride.trim();
      apiKey = trimmed.isEmpty ? null : trimmed;
    } else {
      final stored = await settingsRepository.readApiKey(config.provider);
      if (stored is Failure<String?>) {
        return Failure(stored.error);
      }
      apiKey = (stored as Success<String?>).value;
    }

    final validationError = validateConfig(
      config,
      apiKey: apiKey,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
    }

    return client.testConnection(config: config, apiKey: apiKey);
  }
}
