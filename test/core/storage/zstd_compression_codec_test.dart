import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/utils/result.dart';

import '../../support/host_zstd_codec.dart';

void main() {
  late HostZstdCompressionCodec codec;
  late CompressedPayloadCodec payloadCodec;

  setUp(() {
    codec = HostZstdCompressionCodec();
    payloadCodec = CompressedPayloadCodec(codec);
  });

  test('round-trips arbitrary binary and empty payloads bit-for-bit', () async {
    final samples = [
      Uint8List(0),
      Uint8List.fromList([0, 1, 2, 255, 128, 64, 32]),
      Uint8List.fromList(List.generate(4096, (i) => (i * 31) % 256)),
    ];

    for (final original in samples) {
      final compressed = await codec.compress(original);
      expect(compressed, isA<Success<Uint8List>>());
      final compressedBytes = (compressed as Success<Uint8List>).value;

      final decompressed = await codec.decompress(compressedBytes);
      expect(decompressed, isA<Success<Uint8List>>());
      expect((decompressed as Success<Uint8List>).value, equals(original));
    }
  });

  test(
    'compresses realistic HL7 FHIR R4 Bundle JSON well below half its size',
    () async {
      final observations = List.generate(
        40,
        (index) => {
          'resourceType': 'Observation',
          'id': 'obs-$index',
          'status': 'final',
          'category': [
            {
              'coding': [
                {
                  'system': 'http://terminology.hl7.org/CodeSystem/observation-category',
                  'code': 'laboratory',
                },
              ],
            },
          ],
          'code': {
            'coding': [
              {'system': 'http://loinc.org', 'code': '2345-7'},
            ],
            'text': 'Glucose [Mass/volume] in Serum or Plasma',
          },
          'valueQuantity': {
            'value': 92.0 + (index % 15),
            'unit': 'mg/dL',
            'system': 'http://unitsofmeasure.org',
            'code': 'mg/dL',
          },
          'referenceRange': [
            {
              'low': {'value': 70.0, 'unit': 'mg/dL'},
              'high': {'value': 99.0, 'unit': 'mg/dL'},
            },
          ],
        },
      );

      final bundle = <String, Object?>{
        'resourceType': 'Bundle',
        'type': 'collection',
        'entry': observations.map((o) => {'resource': o}).toList(),
      };

      final rawBytes = utf8.encode(jsonEncode(bundle));
      final encoded = await payloadCodec.encodeJson(bundle);
      expect(encoded, isA<Success<Uint8List>>());
      final compressedBytes = (encoded as Success<Uint8List>).value;

      expect(
        compressedBytes.length,
        lessThan((rawBytes.length * 0.45).round()),
      );

      final decoded = await payloadCodec.decodeJson(compressedBytes);
      expect(decoded, isA<Success<Map<String, Object?>>>());
      expect((decoded as Success<Map<String, Object?>>).value, equals(bundle));
    },
  );

  test(
    'returns StorageFailure when decompressing corrupted or truncated bytes',
    () async {
      final raw = Uint8List.fromList(
        utf8.encode('patient-glucose-95-mg-dl' * 8),
      );
      final compressed =
          (await codec.compress(raw) as Success<Uint8List>).value;

      final truncated = Uint8List.sublistView(
        compressed,
        0,
        compressed.length - 4,
      );
      final truncatedResult = await codec.decompress(truncated);
      expect(truncatedResult, isA<Failure<Uint8List>>());
      expect(
        (truncatedResult as Failure<Uint8List>).error,
        isA<StorageFailure>(),
      );

      final garbage = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final garbageResult = await codec.decompress(garbage);
      expect(garbageResult, isA<Failure<Uint8List>>());
      expect(
        (garbageResult as Failure<Uint8List>).error,
        isA<StorageFailure>(),
      );
    },
  );
}
