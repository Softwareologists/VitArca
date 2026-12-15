import Flutter
import LocalAuthentication
import Security
import UIKit
import UniformTypeIdentifiers
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let deviceCapabilityChannelName = "tech.softwareologists.vitarca/device_capability"
  private let pdfPickerChannelName = "tech.softwareologists.vitarca/pdf_picker"
  private let secureStorageChannelName = "tech.softwareologists.vitarca/secure_storage"
  private let biometricAuthChannelName = "tech.softwareologists.vitarca/biometric_auth"
  private let keychainServiceName = "tech.softwareologists.vitarca.secure_storage"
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

    let secureStorageChannel = FlutterMethodChannel(
      name: secureStorageChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    secureStorageChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleSecureStorageCall(method: call.method, arguments: call.arguments, result: result)
    }

    let biometricChannel = FlutterMethodChannel(
      name: biometricAuthChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    biometricChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "isAvailable":
        let context = LAContext()
        var authError: NSError?
        result(context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError))
      case "authenticate":
        let args = call.arguments as? [String: Any]
        let reason = (args?["reason"] as? String) ?? "Unlock VitArca"
        self.authenticateWithBiometrics(reason: reason, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleSecureStorageCall(
    method: String,
    arguments: Any?,
    result: FlutterResult
  ) {
    guard let args = arguments as? [String: Any],
          let key = args["key"] as? String,
          !key.isEmpty else {
      result(FlutterError(code: "INVALID_ARGUMENTS", message: "Storage key is required.", details: nil))
      return
    }

    switch method {
    case "read":
      var query = baseKeychainQuery(for: key)
      query[kSecReturnData as String] = kCFBooleanTrue
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      if status == errSecItemNotFound {
        result(nil)
      } else if status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) {
        result(value)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain read failed (\(status)).", details: nil))
      }
    case "write":
      guard let value = args["value"] as? String,
            let data = value.data(using: .utf8) else {
        result(FlutterError(code: "INVALID_ARGUMENTS", message: "Storage value is required.", details: nil))
        return
      }
      let query = baseKeychainQuery(for: key)
      SecItemDelete(query as CFDictionary)
      var addQuery = query
      addQuery[kSecValueData as String] = data
      addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      let status = SecItemAdd(addQuery as CFDictionary, nil)
      if status == errSecSuccess {
        result(nil)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain write failed (\(status)).", details: nil))
      }
    case "delete":
      let status = SecItemDelete(baseKeychainQuery(for: key) as CFDictionary)
      if status == errSecSuccess || status == errSecItemNotFound {
        result(nil)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain delete failed (\(status)).", details: nil))
      }
    case "containsKey":
      var query = baseKeychainQuery(for: key)
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      let status = SecItemCopyMatching(query as CFDictionary, nil)
      if status == errSecSuccess {
        result(true)
      } else if status == errSecItemNotFound {
        result(false)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain query failed (\(status)).", details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func baseKeychainQuery(for key: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainServiceName,
      kSecAttrAccount as String: key,
    ]
  }

  private func authenticateWithBiometrics(reason: String, result: @escaping FlutterResult) {
    let context = LAContext()
    var authError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
      result("notAvailable")
      return
    }
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, error in
      DispatchQueue.main.async {
        if success {
          result("authenticated")
          return
        }
        guard let laError = error as? LAError else {
          result("failed")
          return
        }
        switch laError.code {
        case .userCancel, .systemCancel, .userFallback, .appCancel:
          result("cancelled")
        case .biometryLockout:
          result("lockedOut")
        case .biometryNotAvailable, .biometryNotEnrolled:
          result("notAvailable")
        default:
          result("failed")
        }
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
