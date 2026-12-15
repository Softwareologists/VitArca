import 'dart:typed_data';

import 'package:equatable/equatable.dart';

enum ExportScope {
  latestSummary('Latest Summary'),
  last12Months('Last 12 Months'),
  allRecords('All Records');

  const ExportScope(this.label);
  final String label;
}

enum BackupRestoreMode {
  mergeKeepExisting('Merge (keep existing)'),
  mergeOverwrite('Overwrite matching'),
  replaceAll('Replace all data');

  const BackupRestoreMode(this.label);
  final String label;
}

class BackupArchiveHeader extends Equatable {
  const BackupArchiveHeader({
    required this.formatVersion,
    required this.kdfAlgorithm,
    required this.cipherAlgorithm,
    required this.compressionAlgorithm,
    required this.hasAttachments,
    required this.iterations,
    required this.salt,
    required this.nonce,
    required this.tagLength,
    required this.headerBytes,
  });

  final int formatVersion;
  final int kdfAlgorithm;
  final int cipherAlgorithm;
  final int compressionAlgorithm;
  final bool hasAttachments;
  final int iterations;
  final Uint8List salt;
  final Uint8List nonce;
  final int tagLength;
  final Uint8List headerBytes;

  @override
  List<Object?> get props => [
    formatVersion,
    kdfAlgorithm,
    cipherAlgorithm,
    compressionAlgorithm,
    hasAttachments,
    iterations,
    salt,
    nonce,
    tagLength,
    headerBytes,
  ];
}

class BackupAttachmentEntry extends Equatable {
  const BackupAttachmentEntry({
    required this.sha256,
    required this.mimeType,
    required this.originalSizeBytes,
    required this.dataBase64,
  });

  factory BackupAttachmentEntry.fromJson(Map<String, Object?> json) {
    final sha256 = json['sha256'];
    final mimeType = json['mimeType'];
    final originalSizeBytes = json['originalSizeBytes'];
    final dataBase64 = json['dataBase64'];
    if (sha256 is! String ||
        sha256.isEmpty ||
        mimeType is! String ||
        mimeType.isEmpty ||
        originalSizeBytes is! int ||
        dataBase64 is! String ||
        dataBase64.isEmpty) {
      throw const FormatException('Invalid backup attachment entry.');
    }
    return BackupAttachmentEntry(
      sha256: sha256,
      mimeType: mimeType,
      originalSizeBytes: originalSizeBytes,
      dataBase64: dataBase64,
    );
  }

  final String sha256;
  final String mimeType;
  final int originalSizeBytes;
  final String dataBase64;

  Map<String, Object?> toJson() => {
    'sha256': sha256,
    'mimeType': mimeType,
    'originalSizeBytes': originalSizeBytes,
    'dataBase64': dataBase64,
  };

  @override
  List<Object?> get props => [sha256, mimeType, originalSizeBytes, dataBase64];
}

class BackupCreationResult extends Equatable {
  const BackupCreationResult({
    required this.bytes,
    required this.profileCount,
    required this.reportCount,
    required this.observationCount,
    required this.attachmentCount,
    required this.uncompressedSizeBytes,
  });

  final Uint8List bytes;
  final int profileCount;
  final int reportCount;
  final int observationCount;
  final int attachmentCount;
  final int uncompressedSizeBytes;

  @override
  List<Object?> get props => [
    bytes,
    profileCount,
    reportCount,
    observationCount,
    attachmentCount,
    uncompressedSizeBytes,
  ];
}

class BackupRestoreSummary extends Equatable {
  const BackupRestoreSummary({
    required this.profilesImported,
    required this.profilesSkipped,
    required this.reportsImported,
    required this.reportsSkipped,
    required this.observationsImported,
    required this.observationsSkipped,
    required this.attachmentsRestored,
    required this.attachmentsSkipped,
  });

  final int profilesImported;
  final int profilesSkipped;
  final int reportsImported;
  final int reportsSkipped;
  final int observationsImported;
  final int observationsSkipped;
  final int attachmentsRestored;
  final int attachmentsSkipped;

  @override
  List<Object?> get props => [
    profilesImported,
    profilesSkipped,
    reportsImported,
    reportsSkipped,
    observationsImported,
    observationsSkipped,
    attachmentsRestored,
    attachmentsSkipped,
  ];
}
