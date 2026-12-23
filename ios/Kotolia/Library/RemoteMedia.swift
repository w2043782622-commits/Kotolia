import Foundation
import KotoliaAudio
import Security
import UIKit

struct MediaServer: Identifiable, Codable, Hashable {
  var id = UUID().uuidString.lowercased()
  var kind = "smb"
  var name = ""
  var address = ""
  var user = ""
  var secret = ""
  var pin = ""

  var payload: Record {
    ["ID": id, "Kind": kind, "Address": address, "User": user, "Secret": secret, "Pin": pin]
  }
}

actor MediaAccounts {
  static let shared = MediaAccounts()
  private let key: Record = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Kotolia") + ".media-servers",
    kSecAttrAccount as String: "servers-v1",
  ]

  #if DEBUG && targetEnvironment(simulator)
  private var fixture: [MediaServer] = []
  #endif

  func all() throws -> [MediaServer] {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-viewingTest") { return fixture }
    #endif
    var query = key
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound { return [] }
    guard status == errSecSuccess, let data = item as? Data else { throw ServerFailure() }
    return try JSONDecoder().decode([MediaServer].self, from: data)
  }

  func update(_ server: MediaServer, remove: Bool = false) throws -> [MediaServer] {
    var list = try all().filter { $0.id != server.id }
    if !remove { list.append(server) }
    list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-viewingTest") { fixture = list; return list }
    #endif
    let fields: Record = [
      kSecValueData as String: try JSONEncoder().encode(list),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(key as CFDictionary, fields as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(key.merging(fields) { _, value in value } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw ServerFailure() }
    return list
  }
}

struct ServerFailure: Error {
  var code = "failed"
  var pin = ""
  var label: String {
    switch code {
    case "invalid": return AppLanguage.text("Check the server address. Use HTTPS outside the local network.")
    case "denied": return AppLanguage.text("Access denied. Check the account, permissions or host key.")
    case "unsupported": return AppLanguage.text("This server does not support the requested operation or byte ranges.")
    case "changed": return AppLanguage.text("The file changed. Open it again from the server.")
    default: return AppLanguage.text("Could not read this server. Check the address, permissions and network.")
    }
  }
}

enum RemoteMedia {
  static func downloadCall(_ request: Record, capacity: Int = 0) async throws -> (Record, Data) {
    do { return try await call(request, capacity: capacity) }
    catch let failure as ServerFailure where failure.code == "throttled" { throw DownloadThrottle() }
  }

  static func call(_ request: Record, capacity: Int = 0) async throws -> (Record, Data) {
    try await Task.detached(priority: .userInitiated) { try perform(request, capacity: capacity) }.value
  }

  /// Blocks until the server has answered, so keep it off the main thread.
  static func perform(_ request: Record, capacity: Int = 0) throws -> (Record, Data) {
    let data = try JSONSerialization.data(withJSONObject: request)
    var buffer = Data(count: capacity)
    let result = String(decoding: data, as: UTF8.self).withCString { raw in
      buffer.withUnsafeMutableBytes { bytes in
        kt_remote_call(raw, bytes.baseAddress, Int32(capacity))
      }
    }
    guard let result else { throw ServerFailure() }
    defer { kt_free(result) }
    let output = Data(bytes: result, count: strlen(result))
    guard let row = try JSONSerialization.jsonObject(with: output) as? Record else { throw ServerFailure() }
    if !row.s("error").isEmpty { throw ServerFailure(code: row.s("error"), pin: row.s("pin")) }
    let count = row.n("count")
    guard (0...capacity).contains(count) else { throw ServerFailure() }
    return (row, buffer.prefix(count))
  }

  static func list(_ server: MediaServer, _ id: String = "", start: Int = 0, limit: Int = 0) async throws -> Record {
    try await call(["Op": "list", "Server": server.payload, "ID": id, "Start": start, "Limit": limit]).0
  }

  static func search(_ server: MediaServer, _ query: String) async throws -> Record {
    try await call(["Op": "search", "Server": server.payload, "Query": query]).0
  }

  /// Large pictures are sharp enough to fill the stage.
  static func poster(_ server: MediaServer, _ id: String, large: Bool = false) async throws -> UIImage? {
    let bytes = try await call(["Op": "poster", "ID": id, "Server": server.payload, "Large": large], capacity: 1048576).1
    try Task.checkCancellation()
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: large ? 1920 : 600,
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: image)
  }
}

extension LibraryStore {
  func openRemote(_ item: Record, poster: UIImage? = nil, download: Bool = false) {
    launch {
      let source = item.s("Source")
      let id = try await Core.call(.addLink(url: source, title: item.fileTitle?.name ?? item.s("Title"))).identifier
      try await self.reload()
      if download, let url = try? PlaybackDownload.mediaURL(source) {
        self.downloadVideo(url, title: item.s("Title"), streamID: id)
      } else if let video = self.media.first(where: { $0.identifier == id }) {
        self.openMedia(video)
      }
      if let poster, let data = await Task.detached(priority: .utility, operation: { poster.jpegData(compressionQuality: 0.85) }).value,
         await CoverFiles.save(id, data: data, time: 0) { self.coverRevision += 1 }
    }
  }
}

extension DownloadHost {
  func remoteTransfer(_ session: PlaybackDownload) async throws {
    let source = session.source
    guard let server = try await MediaAccounts.shared.all().first(where: { $0.id == source.host }) else {
      throw ServerFailure()
    }
    let open = try await session.budget.run(playback: session.startingPlayback(self)) {
      try await RemoteMedia.downloadCall(["Op": "open", "Server": server.payload, "Source": source.absoluteString]).0
    }
    let handle = open.s("handle")
    do {
      try await readRemote(session, open: open, handle: handle)
    } catch {
      _ = try? await RemoteMedia.call(["Op": "close", "Handle": handle])
      throw error
    }
    _ = try? await RemoteMedia.call(["Op": "close", "Handle": handle])
  }

  private func readRemote(_ session: PlaybackDownload, open: Record, handle: String) async throws {
    let source = session.source
    try Task.checkCancellation()
    let length = open.n("length")
    session.total = length
    session.rangeValidator = open.s("validator")
    try await session.begin(self, ["length": length, "ext": source.pathExtension,
      "source": source.absoluteString, "validator": session.rangeValidator])
    try await session.fetchRanges(self, length: length, parallel: open.n("parallel") == 1) { offset, count, chunk in
      let data = try await RemoteMedia.downloadCall(["Op": "read", "Handle": handle, "Offset": offset], capacity: count).1
      try Task.checkCancellation()
      guard data.count == count else { throw ServerFailure() }
      try await Task.detached { try data.write(to: chunk) }.value
      session.received += count
    }
  }
}
