import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/data/method_channel_device_capability_service.dart';
import 'package:open_health/features/parsing/domain/device_capability.dart';
import 'package:open_health/features/parsing/domain/local_model_models.dart';
import 'package:open_health/features/parsing/domain/model_compatibility_evaluator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const evaluator = ModelCompatibilityEvaluator();

  group('ModelCompatibilityEvaluator', () {
    test('rejects all local models on sub-2 GB devices', () {
      const sub2Gb = DeviceCapability(
        totalRamMb: 1536,
        availableRamMb: 600,
        freeStorageMb: 4096,
        isLowRamDevice: true,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: sub2Gb);
      expect(assessments, isNotEmpty);
      expect(assessments.every((a) => a.isUnsupported), isTrue);
      expect(
        assessments.every(
          (a) => a.reason == ModelIncompatibilityReason.insufficientTotalRam,
        ),
        isTrue,
      );
      expect(evaluator.recommendModel(capability: sub2Gb), isNull);
    });

    test('2 GB low-RAM device recommends NuExtract-tiny and disables larger models', () {
      const twoGb = DeviceCapability(
        totalRamMb: 2048,
        availableRamMb: 900,
        freeStorageMb: 1200,
        isLowRamDevice: true,
        socModel: 'MT6765',
        cpuCores: 8,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: twoGb);
      final byId = {for (final a in assessments) a.spec.id: a};

      expect(
        byId['nuextract_tiny_0_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(byId['nuextract_tiny_0_5b_q4']?.isSelectable, isTrue);

      for (final entry in byId.entries) {
        if (entry.key == 'nuextract_tiny_0_5b_q4') continue;
        expect(entry.value.isUnsupported, isTrue);
        expect(entry.value.reasonMessage, isNotEmpty);
      }
      expect(
        evaluator.recommendModel(capability: twoGb)?.id,
        equals('nuextract_tiny_0_5b_q4'),
      );
    });

    test('rejects even ultra-light model when free storage is below 1 GB', () {
      const lowStorage2Gb = DeviceCapability(
        totalRamMb: 2048,
        availableRamMb: 900,
        freeStorageMb: 512,
        isLowRamDevice: true,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: lowStorage2Gb);
      final tiny = assessments.firstWhere(
        (a) => a.spec.id == 'nuextract_tiny_0_5b_q4',
      );

      expect(tiny.isUnsupported, isTrue);
      expect(
        tiny.reason,
        equals(ModelIncompatibilityReason.insufficientStorage),
      );
      expect(tiny.reasonMessage, contains('free storage'));
      expect(evaluator.recommendModel(capability: lowStorage2Gb), isNull);
    });

    test('4 GB device recommends Qwen 2.5 1.5B, supports lighter tiers, and blocks 6 GB+ models', () {
      const fourGb = DeviceCapability(
        totalRamMb: 4096,
        availableRamMb: 2000,
        freeStorageMb: 4096,
        platform: 'android',
      );

      final assessments = evaluator.evaluateCatalog(capability: fourGb);
      final byId = {for (final a in assessments) a.spec.id: a};

      expect(
        byId['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        byId['nuextract_tiny_0_5b_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      expect(
        byId['smoldocling_256m_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      expect(
        byId['qwen2_5_3b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );
      expect(
        byId['phi4_mini_3_8b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );
      expect(
        byId['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );
    });

    test('6 GB device recommends Qwen 2.5 3B when memory is healthy and downgrades under memory pressure', () {
      const healthySixGb = DeviceCapability(
        totalRamMb: 6144,
        availableRamMb: 3400,
        freeStorageMb: 8192,
        platform: 'ios',
      );

      final healthy = {
        for (final a in evaluator.evaluateCatalog(capability: healthySixGb))
          a.spec.id: a,
      };
      expect(
        healthy['qwen2_5_3b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        healthy['phi4_mini_3_8b_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      expect(
        healthy['nuextract_1_5_3_8b_q4']?.status,
        equals(ModelCompatibilityStatus.supported),
      );
      expect(
        healthy['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientTotalRam),
      );

      const pressuredSixGb = DeviceCapability(
        totalRamMb: 6144,
        availableRamMb: 2700,
        freeStorageMb: 8192,
        platform: 'ios',
      );

      final pressured = {
        for (final a in evaluator.evaluateCatalog(capability: pressuredSixGb))
          a.spec.id: a,
      };
      expect(
        pressured['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(
        pressured['qwen2_5_3b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientAvailableRam),
      );
      expect(
        pressured['nuextract_1_5_3_8b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientAvailableRam),
      );
      expect(
        pressured['phi4_mini_3_8b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientAvailableRam),
      );
    });

    test('8 GB flagship recommends Gemma 3n E4B, enforces storage gate, and exempts installed models from download storage check', () {
      const eightGbHealthy = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 5200,
        freeStorageMb: 12288,
        socModel: 'SM8650',
        cpuCores: 8,
        platform: 'android',
      );

      final healthy = evaluator.evaluateCatalog(capability: eightGbHealthy);
      expect(
        healthy.firstWhere((a) => a.spec.id == 'gemma_3n_e4b_q4').status,
        equals(ModelCompatibilityStatus.recommended),
      );
      expect(healthy.every((a) => a.isSelectable), isTrue);

      const eightGbLowStorage = DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 5200,
        freeStorageMb: 3072,
        platform: 'android',
      );

      final lowStorage = {
        for (final a in evaluator.evaluateCatalog(
          capability: eightGbLowStorage,
        ))
          a.spec.id: a,
      };
      expect(
        lowStorage['gemma_3n_e4b_q4']?.reason,
        equals(ModelIncompatibilityReason.insufficientStorage),
      );
      expect(
        lowStorage['qwen2_5_1_5b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );

      final installedExempt = {
        for (final a in evaluator.evaluateCatalog(
          capability: eightGbLowStorage,
          installedModelIds: const {'gemma_3n_e4b_q4'},
        ))
          a.spec.id: a,
      };
      expect(
        installedExempt['gemma_3n_e4b_q4']?.status,
        equals(ModelCompatibilityStatus.recommended),
      );
    });
  });

  group('MethodChannelDeviceCapabilityService', () {
    const channel = MethodChannel('dev.openhealth/device_capability_test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('parses valid native capability payload', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, equals('getDeviceCapabilities'));
        return <String, Object?>{
          'totalRamMb': 8192,
          'availableRamMb': 4800,
          'freeStorageMb': 16384,
          'isLowRamDevice': false,
          'socModel': 'Tensor G4',
          'cpuCores': 8,
          'platform': 'android',
        };
      });

      final service = MethodChannelDeviceCapabilityService(channel: channel);
      final result = await service.getCapabilities();
      expect(result, isA<Success<DeviceCapability>>());

      final cap = (result as Success<DeviceCapability>).value;
      expect(cap.totalRamMb, equals(8192));
      expect(cap.availableRamMb, equals(4800));
      expect(cap.freeStorageMb, equals(16384));
      expect(cap.isLowRamDevice, isFalse);
      expect(cap.socModel, equals('Tensor G4'));
      expect(cap.cpuCores, equals(8));
      expect(cap.platform, equals('android'));
    });

    test(
      'returns PlatformFailure on invalid metrics or missing plugin',
      () async {
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => <String, Object?>{'totalRamMb': 0},
        );

        final service = MethodChannelDeviceCapabilityService(channel: channel);
        final invalidResult = await service.getCapabilities();
        expect(invalidResult, isA<Failure<DeviceCapability>>());
        expect(
          (invalidResult as Failure<DeviceCapability>).error,
          isA<PlatformFailure>(),
        );

        messenger.setMockMethodCallHandler(channel, null);
        final missingResult = await service.getCapabilities();
        expect(missingResult, isA<Failure<DeviceCapability>>());
        expect(
          (missingResult as Failure<DeviceCapability>).error,
          isA<PlatformFailure>(),
        );
      },
    );
  });

  test('LocalModelCatalog.builtIn satisfies hardware-adaptive tier and integrity invariants', () {
    final models = LocalModelCatalog.builtIn;
    expect(models.length, greaterThanOrEqualTo(7));

    final ids = models.map((m) => m.id).toSet();
    expect(ids.length, equals(models.length));

    final shaRegex = RegExp(r'^[0-9a-f]{64}$');
    for (final spec in models) {
      expect(spec.downloadUrl, startsWith('https://'));
      expect(shaRegex.hasMatch(spec.sha256), isTrue, reason: spec.id);
      expect(spec.expectedSizeBytes, greaterThan(0));
      expect(spec.minRamMb, greaterThanOrEqualTo(2048));
      expect(spec.minFreeStorageMb, greaterThanOrEqualTo(1024));
      expect(spec.minAvailableRamMb, greaterThan(0));
    }

    expect(
      models.any(
        (m) => m.tier == ModelRamTier.ultraLight && m.minRamMb == 2048,
      ),
      isTrue,
    );
    expect(
      models.any((m) => m.modality == ModelModality.visionLanguage),
      isTrue,
    );
    expect(models.any((m) => m.modality == ModelModality.textOnly), isTrue);
  });
}
