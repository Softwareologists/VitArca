import 'package:equatable/equatable.dart';
import 'package:open_health/features/backup/domain/backup_models.dart';

class QrTransferFrame extends Equatable {
  const QrTransferFrame({
    required this.sessionId,
    required this.frameIndex,
    required this.totalFrames,
    required this.payloadDigest,
    required this.frameChecksum,
    required this.chunkBase64Url,
    required this.rawWireText,
  });

  final String sessionId;
  final int frameIndex;
  final int totalFrames;
  final String payloadDigest;
  final String frameChecksum;
  final String chunkBase64Url;
  final String rawWireText;

  @override
  List<Object?> get props => [
    sessionId,
    frameIndex,
    totalFrames,
    payloadDigest,
    frameChecksum,
    chunkBase64Url,
    rawWireText,
  ];
}

class QrTransferPacket extends Equatable {
  const QrTransferPacket({
    required this.sessionId,
    required this.scope,
    required this.payloadDigest,
    required this.rawJsonBytes,
    required this.compressedBytes,
    required this.frames,
    this.profileName,
  });

  final String sessionId;
  final ExportScope scope;
  final String payloadDigest;
  final int rawJsonBytes;
  final int compressedBytes;
  final List<QrTransferFrame> frames;
  final String? profileName;

  @override
  List<Object?> get props => [
    sessionId,
    scope,
    payloadDigest,
    rawJsonBytes,
    compressedBytes,
    frames,
    profileName,
  ];
}

enum QrFrameIngestStatus {
  accepted,
  duplicate,
  rejectedInvalidFormat,
  rejectedChecksumMismatch,
  rejectedSessionMismatch,
}

class QrReassemblyProgress extends Equatable {
  const QrReassemblyProgress({
    required this.status,
    required this.receivedCount,
    required this.totalFrames,
    required this.receivedIndices,
    required this.missingIndices,
    this.sessionId,
    this.errorMessage,
  });

  final QrFrameIngestStatus status;
  final int receivedCount;
  final int totalFrames;
  final Set<int> receivedIndices;
  final List<int> missingIndices;
  final String? sessionId;
  final String? errorMessage;

  bool get isComplete => totalFrames > 0 && receivedCount == totalFrames;

  @override
  List<Object?> get props => [
    status,
    receivedCount,
    totalFrames,
    receivedIndices,
    missingIndices,
    sessionId,
    errorMessage,
  ];
}
