import Foundation
import KotoliaAudio

enum Diagnostics {
  private static let queue = DispatchQueue(label: "KotoliaDiagnostics", qos: .utility)
  private static let cache: URL = {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-viewingTest") {
        return Core.root.appending(path: "Diagnostics", directoryHint: .isDirectory)
      }
    #endif
    return .cachesDirectory
  }()
  private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
  private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"

  // Swift initializes this once, even when the first requests arrive concurrently.
  private static let initialized: Void = {
    try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    _ = invoke(["op": "diagnosticStart", "platform": "ios",
                "os": ProcessInfo.processInfo.operatingSystemVersion.majorVersion, "build": Int(build) ?? 0])
  }()

  static func start() { _ = initialized }

  private static func invoke(_ payload: Record) -> Record? {
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let reply = kt_call(cache.path, String(decoding: data, as: UTF8.self)) else { return nil }
    defer { kt_free(reply) }
    return try? JSONSerialization.jsonObject(with: Data(bytes: reply, count: strlen(reply))) as? Record
  }

  static func event(_ name: String, code: Int = 0) {
    queue.async {
      start()
      _ = invoke(["op": "diagnosticEvent", "event": name, "code": code])
    }
  }

  static func snapshot() async -> String? {
    await withCheckedContinuation { continuation in
      queue.async {
        start()
        guard let text = invoke(["op": "diagnosticExport"])?["text"] as? String else {
          continuation.resume(returning: nil)
          return
        }
        #if targetEnvironment(simulator)
          let device = "simulator"
        #else
          var system = utsname()
          uname(&system)
          let device = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let header = "Kotolia \(version) (\(build)) | iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) | \(device) | UTC"
        continuation.resume(returning: header + "\n\n" + text)
      }
    }
  }
}
