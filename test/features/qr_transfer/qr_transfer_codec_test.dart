import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/fhir/fhir_provenance.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/backup/domain/backup_models.dart';
import 'package:open_health/features/qr_transfer/domain/qr_transfer_codec.dart';
import 'package:open_health/features/qr_transfer/domain/qr_transfer_models.dart';

import '../../support/host_zstd_codec.dart';

FhirBundle _buildLargeSampleBundle() {
  const provenance = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Dr Lal PathLabs',
  );
  const patient = FhirPatient(
    id: 'patient-qr-1',
    displayName: 'Rohan Verma',
    birthDate: '1984-11-08',
    gender: 'male',
    provenance: SourceProvenance(
      sourceType: RecordSourceType.manual,
      sourceName: 'OpenHealth Profile',
    ),
  );

  final observations = <FhirObservation>[
    for (var i = 0; i < 18; i++)
      FhirObservation(
        id: 'obs-qr-$i',
        patientId: patient.id,
        reportId: 'rep-qr-1',
        code: FhirCodeableConcept(
          coding: [FhirCoding(system: 'http://loinc.org', code: '2345-$i')],
          text: 'Biomarker Test Panel Item $i',
        ),
        effectiveDateTime: DateTime.utc(2026, 12, 1, 9, i),
        valueQuantity: FhirQuantity(value: 80.0 + i, unit: 'mg/dL'),
        referenceRange: const [
          FhirReferenceRange(
            low: FhirQuantity(value: 70, unit: 'mg/dL'),
            high: FhirQuantity(value: 110, unit: 'mg/dL'),
          ),
        ],
        interpretation: ObservationInterpretation.normal,
        provenance: provenance,
      ),
  ];

  final report = FhirDiagnosticReport(
    id: 'rep-qr-1',
    patientId: patient.id,
    title: 'Comprehensive Metabolic & Lipid Panel',
    effectiveDateTime: DateTime.utc(2026, 12, 1, 9, 0),
    observationIds: observations.map((o) => o.id).toList(),
    provenance: provenance,
  );

  return FhirBundle(
    id: 'bundle-qr-test',
    timestamp: DateTime.utc(2026, 12, 1, 9, 0),
    entries: [patient, report, ...observations],
  );
}

void main() {
  late QrTransferCodec codec;

  setUp(() {
    codec = QrTransferCodec(compressionCodec: HostZstdCompressionCodec());
  });

  test('compresses bundle, chunks into multiple frames, and reassembles out-of-order with duplicates', () async {
    final bundle = _buildLargeSampleBundle();
    final packetResult = await codec.encodeBundle(
      bundle: bundle,
      scope: ExportScope.allRecords,
      profileName: 'Rohan Verma',
      maxChunkBytes: 220,
    );
    expect(packetResult, isA<Success<QrTransferPacket>>());
    final packet = (packetResult as Success<QrTransferPacket>).value;

    expect(packet.compressedBytes, lessThan(packet.rawJsonBytes));
    expect(packet.frames.length, greaterThan(2));

    final reassembler = codec.createReassembler();
    final reversed = packet.frames.reversed.toList();

    for (var i = 0; i < reversed.length; i++) {
      final progress = reassembler.ingestFrame(reversed[i].rawWireText);
      expect(progress.status, QrFrameIngestStatus.accepted);
      expect(progress.receivedCount, i + 1);
    }

    // Duplicate frame does not corrupt state or fail completion.
    final dupProgress = reassembler.ingestFrame(
      packet.frames.first.rawWireText,
    );
    expect(dupProgress.status, QrFrameIngestStatus.duplicate);
    expect(dupProgress.isComplete, isTrue);

    final decodedResult = await reassembler.assembleAndDecode();
    expect(decodedResult, isA<Success<FhirBundle>>());
    final decoded = (decodedResult as Success<FhirBundle>).value;
    expect(decoded, equals(bundle));
  });

  test('rejects corrupted frame checksum and session mismatch without poisoning active transfer', () async {
    final bundle = _buildLargeSampleBundle();
    final packet = (await codec.encodeBundle(
      bundle: bundle,
      scope: ExportScope.latestSummary,
      maxChunkBytes: 220,
    ) as Success<QrTransferPacket>).value;

    final reassembler = codec.createReassembler();

    // Ingest frame 1 validly.
    final first = reassembler.ingestFrame(packet.frames[0].rawWireText);
    expect(first.status, QrFrameIngestStatus.accepted);

    // Corrupt 1 character in frame 2's payload.
    final f2Parts = packet.frames[1].rawWireText.split('|');
    final badPayload =
        (f2Parts[5][0] == 'A' ? 'B' : 'A') + f2Parts[5].substring(1);
    f2Parts[5] = badPayload;
    final corruptedProgress = reassembler.ingestFrame(f2Parts.join('|'));
    expect(
      corruptedProgress.status,
      QrFrameIngestStatus.rejectedChecksumMismatch,
    );
    expect(corruptedProgress.receivedCount, 1);

    // Frame from a different session is rejected.
    final otherBundle = FhirBundle(
      id: 'other-bundle',
      timestamp: DateTime.utc(2026, 12, 2),
      entries: const [
        FhirPatient(
          id: 'other-p',
          displayName: 'Other User',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: 'OpenHealth Profile',
          ),
        ),
      ],
    );
    final otherPacket = (await codec.encodeBundle(
      bundle: otherBundle,
      scope: ExportScope.allRecords,
    ) as Success<QrTransferPacket>).value;
    final mismatchProgress = reassembler.ingestFrame(
      otherPacket.frames.first.rawWireText,
    );
    expect(
      mismatchProgress.status,
      QrFrameIngestStatus.rejectedSessionMismatch,
    );
    expect(mismatchProgress.receivedCount, 1);

    // Malformed string rejected.
    final invalidProgress = reassembler.ingestFrame('NOT-OHQR-DATA');
    expect(invalidProgress.status, QrFrameIngestStatus.rejectedInvalidFormat);

    // Feeding the real remaining frames completes cleanly.
    for (var i = 1; i < packet.frames.length; i++) {
      final progress = reassembler.ingestFrame(packet.frames[i].rawWireText);
      expect(progress.status, QrFrameIngestStatus.accepted);
    }
    final assembled = await reassembler.assembleAndDecode();
    expect(assembled, isA<Success<FhirBundle>>());
    expect((assembled as Success<FhirBundle>).value, equals(bundle));
  });
}
