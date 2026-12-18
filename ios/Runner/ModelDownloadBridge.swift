import Flutter
import Foundation
import os

/// Serves the model_download channels with one background URLSession. The session outlives the
/// app process, so final states live in UserDefaults and a later launch can read them. It never
/// hashes or activates the file; Dart does that. Logs carry the model id and byte counts, never
/// the URL.
final class ModelDownloadBridge: NSObject, FlutterStreamHandler, URLSessionDownloadDelegate {
  static let sessionIdentifier = "tech.softwareologists.vitarca.model-download"
  private static let defaultsPrefix = "tech.softwareologists.vitarca.model_download."
  private static let resumePolicyPrefix = "tech.softwareologists.vitarca.model_download.resumePolicy."
  private static let activePolicyPrefix = "tech.softwareologists.vitarca.model_download.activePolicy."
  private static let resumePrefix = "tech.softwareologists.vitarca.model_download.resume."

  private let logger = Logger(subsystem: "tech.softwareologists.vitarca", category: "VitArcaLlm")
  private let defaults = UserDefaults.standard
  private var eventSink: FlutterEventSink?
  private var backgroundCompletionHandler: (() -> Void)?
  private var lastProgressWrite: [String: Date] = [:]

  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: ModelDownloadBridge.sessionIdentifier)
    config.sessionSendsLaunchEvents = true
    config.waitsForConnectivity = true
    config.isDiscretionary = false
    return URLSession(configuration: config, delegate: self, delegateQueue: nil)
  }()

  private static var applicationSupportPath: String? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path
  }

  /// The app container path can change across updates, so the stored path is relative to
  /// Application Support when it lives there.
  private static func relativePartPath(_ partPath: String) -> String {
    guard let root = applicationSupportPath, partPath.hasPrefix(root + "/") else { return partPath }
    return String(partPath.dropFirst(root.count + 1))
  }

  private static func resolvePartPath(_ stored: String) -> String {
    guard !stored.hasPrefix("/"), let root = applicationSupportPath else { return stored }
    return root + "/" + stored
  }

  /// Models are re-downloadable, so they stay out of iCloud and device backups.
  private static func excludeFromBackup(_ directory: URL) {
    var url = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
  }

  /// Touching the session reattaches the delegate so events from a previous process arrive.
  func attachSession(completionHandler: @escaping () -> Void) {
    backgroundCompletionHandler = completionHandler
    _ = session
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
      let modelId = args["modelId"] as? String, !modelId.isEmpty
    else {
      result(FlutterError(code: "BAD_ARGS", message: "modelId is required", details: nil))
      return
    }
    switch call.method {
    case "enqueue":
      guard let urlString = args["url"] as? String, let url = URL(string: urlString),
        let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
        url.host != nil,
        let partPath = args["partPath"] as? String, !partPath.isEmpty
      else {
        result(FlutterError(code: "BAD_ARGS", message: "url and partPath are required", details: nil))
        return
      }
      let unmeteredOnly = (args["unmeteredOnly"] as? Bool) ?? true
      enqueue(modelId: modelId, url: url, partPath: partPath, unmeteredOnly: unmeteredOnly) {
        result(self.statusMap(modelId: modelId, taskState: "queued"))
      }
    case "cancel":
      cancel(modelId: modelId) {
        result(self.statusMap(modelId: modelId, taskState: nil))
      }
    case "status":
      session.getAllTasks { tasks in
        let task = tasks.first { $0.taskDescription == modelId }
        let taskState: String? = task.map { $0.state == .running ? "running" : "queued" }
        DispatchQueue.main.async {
          result(self.statusMap(modelId: modelId, taskState: taskState))
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func enqueue(
    modelId: String, url: URL, partPath: String, unmeteredOnly: Bool,
    completion: @escaping () -> Void
  ) {
    session.getAllTasks { tasks in
      if tasks.contains(where: { $0.taskDescription == modelId }) {
        DispatchQueue.main.async { completion() }
        return
      }
      self.clearState(modelId: modelId)
      self.defaults.set(
        Self.relativePartPath(partPath), forKey: Self.defaultsPrefix + modelId + ".partPath")
      let modelsDirectory = URL(fileURLWithPath: partPath).deletingLastPathComponent()
      try? FileManager.default.createDirectory(
        at: modelsDirectory, withIntermediateDirectories: true)
      Self.excludeFromBackup(modelsDirectory)
      let task: URLSessionDownloadTask
      let policy = "\(url.absoluteString)|\(unmeteredOnly)"
      let resumeData = self.defaults.data(forKey: Self.resumePrefix + modelId)
      let resumePolicy = self.defaults.string(forKey: Self.resumePolicyPrefix + modelId)
      self.defaults.removeObject(forKey: Self.resumePrefix + modelId)
      self.defaults.removeObject(forKey: Self.resumePolicyPrefix + modelId)
      if let resumeData = resumeData, resumePolicy == policy {
        task = self.session.downloadTask(withResumeData: resumeData)
      } else {
        var request = URLRequest(url: url)
        request.allowsExpensiveNetworkAccess = !unmeteredOnly
        request.allowsConstrainedNetworkAccess = !unmeteredOnly
        task = self.session.downloadTask(with: request)
      }
      task.taskDescription = modelId
      self.defaults.set(policy, forKey: Self.activePolicyPrefix + modelId)
      task.resume()
      self.logger.info("download enqueued model=\(modelId, privacy: .public)")
      DispatchQueue.main.async { completion() }
    }
  }

  private func cancel(modelId: String, completion: @escaping () -> Void) {
    clearState(modelId: modelId)
    defaults.removeObject(forKey: Self.resumePrefix + modelId)
    defaults.removeObject(forKey: Self.resumePolicyPrefix + modelId)
    defaults.removeObject(forKey: Self.activePolicyPrefix + modelId)
    session.getAllTasks { tasks in
      tasks.filter { $0.taskDescription == modelId }.forEach { $0.cancel() }
      DispatchQueue.main.async { completion() }
    }
  }

  private func clearState(modelId: String) {
    for suffix in ["state", "received", "total", "error", "partPath"] {
      defaults.removeObject(forKey: Self.defaultsPrefix + modelId + "." + suffix)
    }
  }

  private func record(
    modelId: String, state: String, received: Int64, total: Int64, error: String?
  ) {
    let base = Self.defaultsPrefix + modelId + "."
    defaults.set(state, forKey: base + "state")
    defaults.set(received, forKey: base + "received")
    defaults.set(total, forKey: base + "total")
    if let error = error { defaults.set(error, forKey: base + "error") } else { defaults.removeObject(forKey: base + "error") }
  }

  private func statusMap(modelId: String, taskState: String?) -> [String: Any?] {
    let base = Self.defaultsPrefix + modelId + "."
    let stored = defaults.string(forKey: base + "state")
    var state = "none"
    if let stored = stored {
      state = stored
    } else if let taskState = taskState {
      state = taskState
    }
    return [
      "modelId": modelId,
      "state": state,
      "receivedBytes": defaults.object(forKey: base + "received") as? Int64 ?? 0,
      "totalBytes": defaults.object(forKey: base + "total") as? Int64 ?? 0,
      "error": defaults.string(forKey: base + "error"),
    ]
  }

  private func emit(modelId: String, taskState: String?) {
    DispatchQueue.main.async {
      self.eventSink?(self.statusMap(modelId: modelId, taskState: taskState))
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard let modelId = downloadTask.taskDescription else { return }
    let now = Date()
    if let last = lastProgressWrite[modelId], now.timeIntervalSince(last) < 0.5 { return }
    lastProgressWrite[modelId] = now
    let base = Self.defaultsPrefix + modelId + "."
    defaults.set(totalBytesWritten, forKey: base + "received")
    defaults.set(max(totalBytesExpectedToWrite, 0), forKey: base + "total")
    emit(modelId: modelId, taskState: "running")
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
  ) {
    guard let modelId = downloadTask.taskDescription else { return }
    let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
      let base = Self.defaultsPrefix + modelId + "."
      record(
        modelId: modelId, state: "failed",
        received: defaults.object(forKey: base + "received") as? Int64 ?? 0,
        total: defaults.object(forKey: base + "total") as? Int64 ?? 0,
        error: "HTTP \(status)")
      logger.error("download failed model=\(modelId, privacy: .public) status=\(status)")
      return
    }
    guard let storedPath = defaults.string(forKey: Self.defaultsPrefix + modelId + ".partPath")
    else {
      record(modelId: modelId, state: "failed", received: 0, total: 0, error: "Missing part path")
      return
    }
    let partPath = Self.resolvePartPath(storedPath)
    do {
      let manager = FileManager.default
      let destination = URL(fileURLWithPath: partPath)
      try manager.createDirectory(
        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      Self.excludeFromBackup(destination.deletingLastPathComponent())
      if manager.fileExists(atPath: partPath) { try manager.removeItem(at: destination) }
      try manager.moveItem(at: location, to: destination)
      let size = (try manager.attributesOfItem(atPath: partPath)[.size] as? Int64) ?? 0
      record(modelId: modelId, state: "completed", received: size, total: size, error: nil)
      logger.info("download completed model=\(modelId, privacy: .public) bytes=\(size)")
    } catch {
      record(modelId: modelId, state: "failed", received: 0, total: 0, error: "Could not store file")
      logger.error("download store failed model=\(modelId, privacy: .public)")
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let modelId = task.taskDescription else { return }
    defer { emit(modelId: modelId, taskState: nil) }
    guard let error = error as NSError? else { return }
    let hasRecord = defaults.string(forKey: Self.defaultsPrefix + modelId + ".partPath") != nil
    guard hasRecord else { return }
    if let resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
      defaults.set(resumeData, forKey: Self.resumePrefix + modelId)
      if let policy = defaults.string(forKey: Self.activePolicyPrefix + modelId) {
        defaults.set(policy, forKey: Self.resumePolicyPrefix + modelId)
      }
    }
    let base = Self.defaultsPrefix + modelId + "."
    record(
      modelId: modelId, state: "failed",
      received: defaults.object(forKey: base + "received") as? Int64 ?? 0,
      total: defaults.object(forKey: base + "total") as? Int64 ?? 0,
      error: "\(error.domain) \(error.code)")
    logger.error("download failed model=\(modelId, privacy: .public) code=\(error.code)")
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    DispatchQueue.main.async {
      self.backgroundCompletionHandler?()
      self.backgroundCompletionHandler = nil
    }
  }
}
