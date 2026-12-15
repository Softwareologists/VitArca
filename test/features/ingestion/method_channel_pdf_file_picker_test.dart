import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/errors/app_failure.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/ingestion/data/method_channel_pdf_file_picker.dart';
import 'package:vitarca/features/ingestion/domain/pdf_file_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    'tech.softwareologists.vitarca/pdf_picker_test',
  );
  late MethodChannelPdfFilePicker picker;

  setUp(() {
    picker = MethodChannelPdfFilePicker(channel: channel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'returns PickedPdfFile when platform channel supplies bytes and name',
    () async {
      final sampleBytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, equals('pickPdf'));
            return <Object?, Object?>{
              'fileName': 'apollo_cbc.pdf',
              'bytes': sampleBytes,
            };
          });

      final result = await picker.pickPdf();
      expect(result, isA<Success<PickedPdfFile?>>());
      final picked = (result as Success<PickedPdfFile?>).value!;
      expect(picked.fileName, equals('apollo_cbc.pdf'));
      expect(picked.bytes, equals(sampleBytes));
    },
  );

  test('returns Success(null) when user cancels platform picker', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);

    final result = await picker.pickPdf();
    expect(result, isA<Success<PickedPdfFile?>>());
    expect((result as Success<PickedPdfFile?>).value, isNull);
  });

  test(
    'returns PlatformFailure on malformed payload or PlatformException',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => <Object?, Object?>{'fileName': 'bad.pdf'},
          );

      final malformed = await picker.pickPdf();
      expect(malformed, isA<Failure<PickedPdfFile?>>());
      expect(
        (malformed as Failure<PickedPdfFile?>).error,
        isA<PlatformFailure>(),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            throw PlatformException(
              code: 'PDF_PICK_ERROR',
              message: 'Permission denied',
            );
          });

      final platformError = await picker.pickPdf();
      expect(platformError, isA<Failure<PickedPdfFile?>>());
      final failure = (platformError as Failure<PickedPdfFile?>).error;
      expect(failure, isA<PlatformFailure>());
      expect(failure.message, contains('Permission denied'));
    },
  );
}
