import AVFoundation
import CryptoKit
import Network
import UIKit
import UniformTypeIdentifiers

/// File shares have no posters, so their films show a frame of their own. Frames are read once and kept in the cache.
@MainActor
enum RemoteStills {
  /// One film at a time leaves the server and the player their bandwidth.
  private static let gate = Turnstile(1)
  private static var refused = Set<String>()
  private static let network: NWPathMonitor = {
    let monitor = NWPathMonitor()
    monitor.start(queue: DispatchQueue(label: "com.siulyn.kotolia.stills.network"))
    return monitor
  }()

  private static func folder(_ server: String) -> URL { .cachesDirectory.appending(path: "stills").appending(path: server) }

  static func forget(_ server: String) { try? FileManager.default.removeItem(at: folder(server)) }

  nonisolated private static func decode(_ file: URL, _ large: Bool) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: large ? 1440 : 600,
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: image)
  }

  /// Nil when the film cannot be read here, or when reading it would use an expensive connection.
  static func frame(_ server: MediaServer, _ source: String, large: Bool) async -> UIImage? {
    // The system player cannot open other containers.
    let kind = (source as NSString).pathExtension.lowercased()
    guard !server.isCatalog, source.hasPrefix("nas://"), ["mp4", "mov", "m4v"].contains(kind) else { return nil }
    let name = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    let target = folder(server.id).appending(path: name + ".jpg")
    if let saved = await Task.detached(operation: { decode(target, large) }).value { return saved }
    let path = network.currentPath
    guard !refused.contains(source), path.status != .satisfied || !path.isExpensive else { return nil }
    return await gate.pass { @MainActor in
      if let saved = await Task.detached(operation: { decode(target, large) }).value { return saved }
      guard !Task.isCancelled else { return nil }
      guard let image = await extract(server, source, kind) else {
        if !Task.isCancelled { refused.insert(source) }
        return nil
      }
      return await Task.detached {
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? image.jpegData(compressionQuality: 0.84)?.write(to: target, options: .atomic)
        return decode(target, large) ?? image
      }.value
    }
  }

  nonisolated private static func extract(_ server: MediaServer, _ source: String, _ kind: String) async -> UIImage? {
    guard let film = await Task.detached(operation: { try? RemoteFilm(server, source, kind) }).value,
          let url = URL(string: "kotolia-still://film/still.\(kind)") else { return nil }
    defer { film.close() }
    let asset = AVURLAsset(url: url)
    asset.resourceLoader.setDelegate(film, queue: film.queue)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 1440, height: 1440)
    guard let duration = try? await asset.load(.duration).seconds, duration.isFinite else { return nil }
    let time = CMTime(seconds: min(30, duration * 0.1), preferredTimescale: 600)
    guard let image = try? await generator.image(at: time).image else { return nil }
    return UIImage(cgImage: image)
  }
}

/// Hands a server file to the system in blocks, and gives up on films that need more than their share to show one frame.
private final class RemoteFilm: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
  let queue = DispatchQueue(label: "com.siulyn.kotolia.stills")
  private let work = DispatchQueue(label: "com.siulyn.kotolia.stills.read", qos: .utility, attributes: .concurrent)
  private let lock = NSLock()
  private let block = 512 * 1024
  private let handle: String
  private let length: Int
  private let type: String
  private var blocks = [Int: Data]()
  private var left = 32
  private var closed = false

  init(_ server: MediaServer, _ source: String, _ kind: String) throws {
    let open = try RemoteMedia.perform(["Op": "open", "Server": server.payload, "Source": source]).0
    handle = open.s("handle")
    length = open.n("length")
    type = (UTType(filenameExtension: kind) ?? .mpeg4Movie).identifier
  }

  func close() {
    work.async { [self] in
      lock.withLock {
        guard !closed else { return }
        closed = true
        blocks.removeAll()
        _ = try? RemoteMedia.perform(["Op": "close", "Handle": handle])
      }
    }
  }

  private func read(_ index: Int) throws -> Data {
    try lock.withLock {
      if let saved = blocks[index] { return saved }
      guard !closed, left > 0 else { throw ServerFailure() }
      left -= 1
      let offset = index * block
      let count = min(block, length - offset)
      let data = try RemoteMedia.perform(["Op": "read", "Handle": handle, "Offset": offset], capacity: count).1
      guard data.count == count else { throw ServerFailure() }
      if blocks.count > 6 { blocks.removeAll() }
      blocks[index] = data
      return data
    }
  }

  func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
    if let information = request.contentInformationRequest {
      information.contentType = type
      information.contentLength = Int64(length)
      information.isByteRangeAccessSupported = true
    }
    guard let wanted = request.dataRequest else {
      request.finishLoading()
      return true
    }
    // The system often asks for everything up to the end and cancels once it has seen enough.
    work.async { [self] in
      do {
        var at = Int(wanted.requestedOffset)
        let end = wanted.requestsAllDataToEndOfResource ? length : min(length, at + wanted.requestedLength)
        while at < end {
          if request.isCancelled { return }
          let data = try read(at / block)
          let from = at % block
          let count = min(data.count - from, end - at)
          wanted.respond(with: data.subdata(in: from ..< from + count))
          at += count
        }
        if !request.isCancelled { request.finishLoading() }
      } catch { if !request.isCancelled { request.finishLoading(with: error) } }
    }
    return true
  }
}
