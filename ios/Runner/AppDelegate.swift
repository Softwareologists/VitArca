import Flutter
import UIKit
import UniformTypeIdentifiers
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let deviceCapabilityChannelName = "dev.openhealth/device_capability"
  private let pdfPickerChannelName = "dev.openhealth/pdf_picker"
  private var pendingPdfPickerResult: FlutterResult?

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

    let pdfPickerChannel = FlutterMethodChannel(
      name: pdfPickerChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    pdfPickerChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "pickPdf" {
        self.presentPdfPicker(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func presentPdfPicker(result: @escaping FlutterResult) {
    guard pendingPdfPickerResult == nil else {
      result(FlutterError(code: "PICKER_BUSY", message: "A PDF picker request is already active.", details: nil))
      return
    }
    guard let presenter = activeRootViewController() else {
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Unable to find active view controller.", details: nil))
      return
    }
    pendingPdfPickerResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.pdf], asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  private func activeRootViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    let window = activeScene?.windows.first { $0.isKeyWindow } ?? activeScene?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    guard let callback = callback else { return }
    guard let url = urls.first else {
      callback(nil)
      return
    }
    do {
      let data = try Data(contentsOf: url)
      let fileName = url.lastPathComponent.isEmpty ? "report.pdf" : url.lastPathComponent
      callback([
        "fileName": fileName,
        "bytes": FlutterStandardTypedData(bytes: data),
      ])
    } catch {
      callback(FlutterError(code: "PDF_PICK_ERROR", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    callback?(nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    callback?(nil)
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
