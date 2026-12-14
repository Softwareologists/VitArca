import Flutter
import UIKit
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let deviceCapabilityChannelName = "dev.openhealth/device_capability"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let capabilityChannel = FlutterMethodChannel(
      name: deviceCapabilityChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    capabilityChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "getDeviceCapabilities" {
        result(self.readDeviceCapabilities())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func readDeviceCapabilities() -> [String: Any] {
    let bytesPerMiB: UInt64 = 1024 * 1024
    let totalRamMb = Int(ProcessInfo.processInfo.physicalMemory / bytesPerMiB)
    let availableRamMb = Int(UInt64(os_proc_available_memory()) / bytesPerMiB)
    let freeStorageMb = readFreeStorageMb(bytesPerMiB: Int64(bytesPerMiB))
    let socModel = readMachineIdentifier()

    return [
      "totalRamMb": totalRamMb,
      "availableRamMb": availableRamMb,
      "freeStorageMb": freeStorageMb,
      "isLowRamDevice": totalRamMb <= 3072,
      "socModel": socModel,
      "cpuCores": ProcessInfo.processInfo.processorCount,
      "platform": "ios",
    ]
  }

  private func readFreeStorageMb(bytesPerMiB: Int64) -> Int {
    let homeUrl = URL(fileURLWithPath: NSHomeDirectory())
    let values = try? homeUrl.resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey,
      .volumeAvailableCapacityKey,
    ])
    if let importantBytes = values?.volumeAvailableCapacityForImportantUsage {
      return Int(importantBytes / bytesPerMiB)
    }
    if let availableBytes = values?.volumeAvailableCapacity {
      return Int(Int64(availableBytes) / bytesPerMiB)
    }
    return 0
  }

  private func readMachineIdentifier() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let mirror = Mirror(reflecting: systemInfo.machine)
    return mirror.children.reduce(into: "") { identifier, element in
      guard let value = element.value as? Int8, value != 0 else { return }
      identifier.append(String(UnicodeScalar(UInt8(value))))
    }
  }
}
