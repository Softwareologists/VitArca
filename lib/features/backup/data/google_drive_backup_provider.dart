import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_models.dart';
import 'package:vitarca/features/backup/domain/cloud_backup_provider.dart';

abstract class GoogleDriveAuthPort {
  Future<Result<bool>> isAvailable();

  Future<Result<CloudAccountInfo?>> currentAccount();

  Future<Result<CloudAccountInfo>> signIn();

  Future<Result<void>> signOut();

  Future<Result<String>> getAccessToken();
}

class MethodChannelGoogleDriveAuthPort implements GoogleDriveAuthPort {
  MethodChannelGoogleDriveAuthPort({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.vitarca/cloud_backup');

  final MethodChannel _channel;

  @override
  Future<Result<bool>> isAvailable() async {
    try {
      final raw = await _channel.invokeMethod<bool>('googleDriveIsAvailable');
      return Success(raw ?? false);
    } on MissingPluginException {
      return const Success(false);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Google Drive availability check failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'googleDriveCurrentAccount',
      );
      if (raw == null) return const Success(null);
      return Success(_parseAccount(raw));
    } on MissingPluginException {
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Failed to read Google account.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CloudAccountInfo>> signIn() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'googleDriveSignIn',
      );
      if (raw == null) {
        return const Failure(
          AuthFailure('Google Drive sign-in was cancelled.'),
        );
      }
      final parsed = _parseAccount(raw);
      if (parsed == null) {
        return const Failure(
          AuthFailure('Google Drive sign-in did not return an account.'),
        );
      }
      return Success(parsed);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Google Drive sign-in is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Google Drive sign-in failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> signOut() async {
    try {
      await _channel.invokeMethod<void>('googleDriveSignOut');
      return const Success(null);
    } on MissingPluginException {
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Google Drive sign-out failed.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String>> getAccessToken() async {
    try {
      final token = await _channel.invokeMethod<String>(
        'googleDriveAccessToken',
      );
      if (token == null || token.trim().isEmpty) {
        return const Failure(
          AuthFailure('Google Drive authorization token is missing.'),
        );
      }
      return Success(token.trim());
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Google Drive auth is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        AuthFailure(
          error.message ?? 'Failed to obtain Google Drive token.',
          cause: error,
        ),
      );
    }
  }

  static CloudAccountInfo? _parseAccount(Map<Object?, Object?> raw) {
    final label = raw['accountLabel'] ?? raw['email'];
    if (label is! String || label.trim().isEmpty) return null;
    final connectedRaw = raw['connectedAt'];
    return CloudAccountInfo(
      backend: CloudBackupBackend.googleDrive,
      accountLabel: label.trim(),
      connectedAt: connectedRaw is String
          ? DateTime.tryParse(connectedRaw)?.toUtc()
          : null,
    );
  }
}

class GoogleDriveBackupProvider implements CloudBackupProvider {
  GoogleDriveBackupProvider({
    required this._authPort,
    http.Client? httpClient,
    this._requestTimeout = const Duration(seconds: 45),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  static const String _driveFilesEndpoint =
      'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadEndpoint =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const String _shaPropertyKey = 'vitarca_sha256';

  final GoogleDriveAuthPort _authPort;
  final http.Client _httpClient;
  final bool _ownsClient;
  final Duration _requestTimeout;

  @override
  CloudBackupBackend get backend => CloudBackupBackend.googleDrive;

  @override
  Future<Result<bool>> isAvailable() => _authPort.isAvailable();

  @override
  Future<Result<CloudAccountInfo?>> currentAccount() =>
      _authPort.currentAccount();

  @override
  Future<Result<CloudAccountInfo>> signIn() => _authPort.signIn();

  @override
  Future<Result<void>> signOut() => _authPort.signOut();

  @override
  Future<Result<CloudBackupSnapshot>> uploadSnapshot({
    required String fileName,
    required Uint8List encryptedBytes,
    required String sha256,
  }) async {
    final tokenResult = await _authPort.getAccessToken();
    if (tokenResult is Failure<String>) {
      return Failure(tokenResult.error);
    }
    final token = (tokenResult as Success<String>).value;

    final boundary = 'vitarca_boundary_${Random.secure().nextInt(0x7fffffff)}';
    final metadataJson = jsonEncode({
      'name': fileName,
      'parents': ['appDataFolder'],
      'mimeType': 'application/octet-stream',
      'appProperties': {_shaPropertyKey: sha256},
    });

    final bodyBuilder = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$metadataJson\r\n'
          '--$boundary\r\n'
          'Content-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(encryptedBytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final uri = Uri.parse(
      '$_driveUploadEndpoint?uploadType=multipart&fields=id,name,size,createdTime,appProperties',
    );
    try {
      final response = await _httpClient
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'multipart/related; boundary=$boundary',
            },
            body: bodyBuilder.takeBytes(),
          )
          .timeout(_requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return Failure(_mapHttpFailure(response.statusCode, response.body));
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, Object?>) {
        return const Failure(
          NetworkFailure('Unexpected response from Google Drive upload.'),
        );
      }
      final snapshot = _parseDriveFile(
        decoded,
        fallbackFileName: fileName,
        fallbackSize: encryptedBytes.length,
        fallbackSha: sha256,
      );
      if (snapshot == null) {
        return const Failure(
          NetworkFailure('Google Drive upload response was missing file ID.'),
        );
      }
      return Success(snapshot);
    } catch (error) {
      return Failure(
        NetworkFailure('Google Drive upload failed: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<CloudBackupSnapshot>>> listSnapshots() async {
    final tokenResult = await _authPort.getAccessToken();
    if (tokenResult is Failure<String>) {
      return Failure(tokenResult.error);
    }
    final token = (tokenResult as Success<String>).value;

    final uri = Uri.parse(_driveFilesEndpoint).replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "trashed = false and name contains '.vabackup'",
        'fields': 'files(id,name,size,createdTime,modifiedTime,appProperties)',
        'orderBy': 'createdTime desc',
      },
    );

    try {
      final response = await _httpClient
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return Failure(_mapHttpFailure(response.statusCode, response.body));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, Object?>) {
        return const Failure(
          NetworkFailure('Unexpected response from Google Drive file list.'),
        );
      }
      final rawFiles = decoded['files'];
      if (rawFiles is! List) {
        return const Success([]);
      }
      final snapshots = <CloudBackupSnapshot>[];
      for (final item in rawFiles) {
        if (item is! Map<String, Object?>) continue;
        final parsed = _parseDriveFile(item);
        if (parsed != null) snapshots.add(parsed);
      }
      return Success(snapshots);
    } catch (error) {
      return Failure(
        NetworkFailure(
          'Failed to list Google Drive backups: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<Uint8List>> downloadSnapshot(String snapshotId) async {
    final tokenResult = await _authPort.getAccessToken();
    if (tokenResult is Failure<String>) {
      return Failure(tokenResult.error);
    }
    final token = (tokenResult as Success<String>).value;

    final uri = Uri.parse(
      '$_driveFilesEndpoint/${Uri.encodeComponent(snapshotId)}?alt=media',
    );
    try {
      final response = await _httpClient
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return Failure(_mapHttpFailure(response.statusCode, response.body));
      }
      return Success(response.bodyBytes);
    } catch (error) {
      return Failure(
        NetworkFailure(
          'Failed to download Google Drive backup: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteSnapshot(String snapshotId) async {
    final tokenResult = await _authPort.getAccessToken();
    if (tokenResult is Failure<String>) {
      return Failure(tokenResult.error);
    }
    final token = (tokenResult as Success<String>).value;

    final uri = Uri.parse(
      '$_driveFilesEndpoint/${Uri.encodeComponent(snapshotId)}',
    );
    try {
      final response = await _httpClient
          .delete(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(_requestTimeout);
      if (response.statusCode == 404) {
        return const Success(null);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return Failure(_mapHttpFailure(response.statusCode, response.body));
      }
      return const Success(null);
    } catch (error) {
      return Failure(
        NetworkFailure(
          'Failed to delete Google Drive backup: $error',
          cause: error,
        ),
      );
    }
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  static CloudBackupSnapshot? _parseDriveFile(
    Map<String, Object?> raw, {
    String? fallbackFileName,
    int? fallbackSize,
    String? fallbackSha,
  }) {
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final name = raw['name'] is String
        ? raw['name']! as String
        : (fallbackFileName ?? 'backup.vabackup');
    final rawSize = raw['size'];
    final sizeBytes = rawSize is int
        ? rawSize
        : (rawSize is String ? int.tryParse(rawSize) : null) ??
              (fallbackSize ?? 0);
    final rawTime = raw['createdTime'] ?? raw['modifiedTime'];
    final createdAt = rawTime is String
        ? (DateTime.tryParse(rawTime)?.toUtc() ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();
    String? sha = fallbackSha;
    final appProps = raw['appProperties'];
    if (appProps is Map<String, Object?> &&
        appProps[_shaPropertyKey] is String) {
      sha = appProps[_shaPropertyKey]! as String;
    }

    return CloudBackupSnapshot(
      id: id,
      fileName: name,
      createdAt: createdAt,
      sizeBytes: sizeBytes,
      sha256: sha,
      backend: CloudBackupBackend.googleDrive,
    );
  }

  static AppFailure _mapHttpFailure(int statusCode, String body) {
    if (statusCode == 401 || statusCode == 403) {
      return const AuthFailure(
        'Google Drive session expired or unauthorized. Please reconnect.',
      );
    }
    return NetworkFailure(
      'Google Drive request failed (HTTP $statusCode).',
      cause: body,
    );
  }
}
