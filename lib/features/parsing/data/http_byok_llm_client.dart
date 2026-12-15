import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/parsing/domain/byok_config_service.dart';
import 'package:vitarca/features/parsing/domain/byok_models.dart';

class HttpByokLlmClient implements ByokLlmClient {
  HttpByokLlmClient({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client(),
      _ownsClient = httpClient == null;

  final http.Client _httpClient;
  final bool _ownsClient;

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  @override
  Future<Result<String>> generateStructuredJson({
    required ByokConfig config,
    required String? apiKey,
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    final validationError = ByokConfigService.validateConfig(
      config,
      apiKey: apiKey,
      requireEnabled: true,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
    }

    final outcome = await _sendChatRequest(
      config: config,
      apiKey: apiKey,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      expectJson: true,
    );
    return outcome.when(
      success: (payload) => Success(payload.content),
      failure: Failure.new,
    );
  }

  @override
  Future<Result<ByokConnectionTestResult>> testConnection({
    required ByokConfig config,
    required String? apiKey,
  }) async {
    final validationError = ByokConfigService.validateConfig(
      config,
      apiKey: apiKey,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
    }

    final stopwatch = Stopwatch()..start();
    final outcome = await _sendChatRequest(
      config: config,
      apiKey: apiKey,
      systemPrompt: 'Respond concisely.',
      userPrompt: 'Reply with {"status":"ok"}',
      expectJson: true,
      maxTokens: 32,
    );
    stopwatch.stop();

    return outcome.when(
      success: (payload) {
        final cleaned = _sanitize(payload.content.trim(), apiKey);
        final preview = cleaned.length <= 120
            ? cleaned
            : '${cleaned.substring(0, 120)}...';
        return Success(
          ByokConnectionTestResult(
            provider: config.provider,
            model: config.model.trim(),
            endpoint: payload.endpoint.toString(),
            latencyMs: stopwatch.elapsedMilliseconds,
            replyPreview: preview.isEmpty ? null : preview,
          ),
        );
      },
      failure: Failure.new,
    );
  }

  Future<Result<({String content, Uri endpoint})>> _sendChatRequest({
    required ByokConfig config,
    required String? apiKey,
    required String systemPrompt,
    required String userPrompt,
    required bool expectJson,
    int? maxTokens,
  }) async {
    final endpoint = _buildEndpoint(config);
    final headers = _buildHeaders(config.provider, apiKey);
    final body = _buildRequestBody(
      config: config,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      expectJson: expectJson,
      maxTokens: maxTokens,
    );

    final http.Response response;
    try {
      response = await _httpClient
          .post(endpoint, headers: headers, body: jsonEncode(body))
          .timeout(config.timeout);
    } on TimeoutException catch (error) {
      return Failure(
        NetworkFailure(
          'BYOK request timed out after ${config.timeout.inMilliseconds}ms.',
          cause: error,
        ),
      );
    } on SocketException catch (error) {
      return Failure(
        NetworkFailure(
          'BYOK network connection failed: ${_sanitize(error.message, apiKey)}',
          cause: error,
        ),
      );
    } on HandshakeException catch (error) {
      return Failure(
        NetworkFailure(
          'BYOK TLS handshake failed: ${_sanitize(error.message, apiKey)}',
          cause: error,
        ),
      );
    } on http.ClientException catch (error) {
      return Failure(
        NetworkFailure(
          'BYOK HTTP client error: ${_sanitize(error.message, apiKey)}',
          cause: error,
        ),
      );
    } catch (error) {
      return Failure(
        NetworkFailure(
          'BYOK request failed: ${_sanitize(error.toString(), apiKey)}',
          cause: error,
        ),
      );
    }

    if (response.statusCode == HttpStatus.unauthorized ||
        response.statusCode == HttpStatus.forbidden) {
      final detail = _extractErrorDetail(response.body, apiKey);
      return Failure(
        AuthFailure(
          'BYOK authentication failed (HTTP ${response.statusCode})'
          '${detail != null ? ': $detail' : '.'}',
        ),
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _extractErrorDetail(response.body, apiKey);
      return Failure(
        NetworkFailure(
          'BYOK request failed (HTTP ${response.statusCode})'
          '${detail != null ? ': $detail' : '.'}',
        ),
      );
    }

    final parsedContent = _extractResponseContent(
      provider: config.provider,
      rawBody: response.body,
      apiKey: apiKey,
    );
    return parsedContent.when(
      success: (text) => Success((content: text, endpoint: endpoint)),
      failure: Failure.new,
    );
  }

  static Uri _buildEndpoint(ByokConfig config) {
    final baseUri = Uri.parse(config.baseUrl.trim());
    final cleanPath = baseUri.path.endsWith('/')
        ? baseUri.path.substring(0, baseUri.path.length - 1)
        : baseUri.path;

    switch (config.provider) {
      case ByokProviderType.openAiCompatible:
        final nextPath = cleanPath.endsWith('/chat/completions')
            ? cleanPath
            : '$cleanPath/chat/completions';
        return baseUri.replace(path: nextPath);
      case ByokProviderType.gemini:
        final rawModel = config.model.trim();
        final cleanModel = rawModel.startsWith('models/')
            ? rawModel.substring('models/'.length)
            : rawModel;
        final nextPath = cleanPath.endsWith(':generateContent')
            ? cleanPath
            : '$cleanPath/models/$cleanModel:generateContent';
        return baseUri.replace(path: nextPath);
      case ByokProviderType.ollama:
        final nextPath = cleanPath.endsWith('/api/chat')
            ? cleanPath
            : '$cleanPath/api/chat';
        return baseUri.replace(path: nextPath);
    }
  }

  static Map<String, String> _buildHeaders(
    ByokProviderType provider,
    String? apiKey,
  ) {
    final trimmedKey = apiKey?.trim();
    final hasKey = trimmedKey != null && trimmedKey.isNotEmpty;

    switch (provider) {
      case ByokProviderType.openAiCompatible:
        return {
          'Content-Type': 'application/json',
          if (hasKey) 'Authorization': 'Bearer $trimmedKey',
        };
      case ByokProviderType.gemini:
        return {
          'Content-Type': 'application/json',
          if (hasKey) 'x-goog-api-key': trimmedKey,
        };
      case ByokProviderType.ollama:
        return {
          'Content-Type': 'application/json',
          if (hasKey) 'Authorization': 'Bearer $trimmedKey',
        };
    }
  }

  static Map<String, Object?> _buildRequestBody({
    required ByokConfig config,
    required String systemPrompt,
    required String userPrompt,
    required bool expectJson,
    int? maxTokens,
  }) {
    final model = config.model.trim();
    switch (config.provider) {
      case ByokProviderType.openAiCompatible:
        return {
          'model': model,
          'temperature': 0,
          if (expectJson) 'response_format': const {'type': 'json_object'},
          'max_tokens': ?maxTokens,
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        };
      case ByokProviderType.gemini:
        return {
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt},
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0,
            if (expectJson) 'responseMimeType': 'application/json',
            'maxOutputTokens': ?maxTokens,
          },
        };
      case ByokProviderType.ollama:
        return {
          'model': model,
          'stream': false,
          if (expectJson) 'format': 'json',
          'options': {'temperature': 0, 'num_predict': ?maxTokens},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        };
    }
  }

  static Result<String> _extractResponseContent({
    required ByokProviderType provider,
    required String rawBody,
    required String? apiKey,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException catch (error) {
      return Failure(
        ParsingFailure('BYOK endpoint returned invalid JSON.', cause: error),
      );
    }

    if (decoded is! Map<String, Object?>) {
      return const Failure(
        ParsingFailure('BYOK endpoint response was not a JSON object.'),
      );
    }

    switch (provider) {
      case ByokProviderType.openAiCompatible:
        final choices = decoded['choices'];
        if (choices is! List<Object?> || choices.isEmpty) {
          return const Failure(
            ParsingFailure('OpenAI-compatible response missing "choices".'),
          );
        }
        final firstChoice = choices.first;
        if (firstChoice is! Map<String, Object?>) {
          return const Failure(
            ParsingFailure('OpenAI-compatible choice entry was malformed.'),
          );
        }
        final message = firstChoice['message'];
        if (message is! Map<String, Object?>) {
          return const Failure(
            ParsingFailure('OpenAI-compatible choice missing "message".'),
          );
        }
        final content = message['content'];
        if (content is String && content.trim().isNotEmpty) {
          return Success(content);
        }
        if (content is List<Object?>) {
          final buffer = StringBuffer();
          for (final part in content) {
            if (part is Map<String, Object?> && part['text'] is String) {
              buffer.write(part['text']! as String);
            }
          }
          final combined = buffer.toString();
          if (combined.trim().isNotEmpty) {
            return Success(combined);
          }
        }
        return const Failure(
          ParsingFailure('OpenAI-compatible response contained empty content.'),
        );

      case ByokProviderType.gemini:
        final candidates = decoded['candidates'];
        if (candidates is! List<Object?> || candidates.isEmpty) {
          final feedback = decoded['promptFeedback'];
          final blockReason = feedback is Map<String, Object?>
              ? feedback['blockReason']
              : null;
          if (blockReason is String && blockReason.trim().isNotEmpty) {
            return Failure(
              ParsingFailure(
                'Gemini blocked the prompt (${_sanitize(blockReason, apiKey)}).',
              ),
            );
          }
          return const Failure(
            ParsingFailure('Gemini response contained no candidates.'),
          );
        }
        final firstCandidate = candidates.first;
        if (firstCandidate is! Map<String, Object?>) {
          return const Failure(
            ParsingFailure('Gemini candidate entry was malformed.'),
          );
        }
        final content = firstCandidate['content'];
        if (content is! Map<String, Object?>) {
          return const Failure(
            ParsingFailure('Gemini candidate missing "content".'),
          );
        }
        final parts = content['parts'];
        if (parts is! List<Object?> || parts.isEmpty) {
          return const Failure(
            ParsingFailure('Gemini candidate content missing "parts".'),
          );
        }
        final buffer = StringBuffer();
        for (final part in parts) {
          if (part is Map<String, Object?> && part['text'] is String) {
            buffer.write(part['text']! as String);
          }
        }
        final text = buffer.toString();
        if (text.trim().isEmpty) {
          return const Failure(
            ParsingFailure('Gemini response contained empty text parts.'),
          );
        }
        return Success(text);

      case ByokProviderType.ollama:
        final message = decoded['message'];
        if (message is Map<String, Object?>) {
          final content = message['content'];
          if (content is String && content.trim().isNotEmpty) {
            return Success(content);
          }
        }
        final responseText = decoded['response'];
        if (responseText is String && responseText.trim().isNotEmpty) {
          return Success(responseText);
        }
        return const Failure(
          ParsingFailure('Ollama response contained empty message content.'),
        );
    }
  }

  static String? _extractErrorDetail(String rawBody, String? apiKey) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return null;

    try {
      final Object? decoded = jsonDecode(trimmed);
      if (decoded is Map<String, Object?>) {
        final error = decoded['error'];
        if (error is Map<String, Object?> && error['message'] is String) {
          return _sanitize((error['message']! as String).trim(), apiKey);
        }
        if (error is String && error.trim().isNotEmpty) {
          return _sanitize(error.trim(), apiKey);
        }
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          return _sanitize(message.trim(), apiKey);
        }
      }
    } on FormatException catch (_) {
      // Malformed JSON error body falls through to raw-body truncation below.
    }

    final sanitized = _sanitize(trimmed, apiKey);
    return sanitized.length <= 160
        ? sanitized
        : '${sanitized.substring(0, 160)}...';
  }

  static String _sanitize(String text, String? apiKey) {
    final trimmedKey = apiKey?.trim();
    if (trimmedKey == null || trimmedKey.isEmpty) {
      return text;
    }
    return text.replaceAll(trimmedKey, '[REDACTED]');
  }
}
