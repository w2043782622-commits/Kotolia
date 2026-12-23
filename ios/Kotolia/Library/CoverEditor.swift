import AVFoundation
import PhotosUI
import SwiftUI

enum CoverFiles {
  static func file(_ id: String, _ ext: String) -> URL {
    Core.root.appending(path: "covers").appending(path: id + "." + ext)
  }

  static func thumbnail(_ data: Data) -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 960
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: image)
  }

  static func save(_ id: String, data: Data?, time: Int? = nil) async -> Bool {
    await Task.detached(priority: .utility) {
      let fm = FileManager.default
      let target = file(id, "jpg")
      let stamp = file(id, "time")
      do {
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let time {
          guard !fm.fileExists(atPath: target.path), !fm.fileExists(atPath: stamp.path) else { return true }
          try Data(String(max(0, time)).utf8).write(to: stamp, options: .atomic)
        }
        if let data {
          guard let jpeg = thumbnail(data)?.jpegData(compressionQuality: 0.85) else { return false }
          try jpeg.write(to: target, options: .atomic)
        } else if time == nil, fm.fileExists(atPath: target.path) {
          try fm.removeItem(at: target)
        }
        if time == nil, fm.fileExists(atPath: stamp.path) { try fm.removeItem(at: stamp) }
        return true
      } catch { return false }
    }.value
  }
}

extension LibraryStore {
  func reconcileSeriesArtwork() async {
    if !checkedSeriesArtwork {
      checkedSeriesArtwork = true
      let saved = await Task.detached(priority: .utility) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Core.root.appending(path: "covers").path)) ?? []
        return files.filter { $0.hasPrefix("series:") && $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) }
      }.value
      seriesArtwork.formUnion(saved)
    }
    if !seriesArtwork.isEmpty {
      let removed = seriesArtwork.subtracting(state.series.map(\.id))
      if !removed.isEmpty {
        seriesArtwork.subtract(removed)
        for id in removed { _ = await CoverFiles.save(id, data: nil) }
      }
    }
  }

  func updateCover(_ id: String, data: Data?, reset: Bool = false) async {
    guard reset || data != nil else { note = AppLanguage.text("Could not use this image"); return }
    let success = await CoverFiles.save(id, data: data)
    if success && id.hasPrefix("series:") {
      if reset { seriesArtwork.remove(id) } else { seriesArtwork.insert(id) }
    }
    coverRevision += 1
    note = success ? AppLanguage.text("Cover updated") : AppLanguage.text("Could not use this image")
  }

  func captureCover(_ id: String, player: AVPlayer) {
    guard let item = player.currentItem else { return }
    let time = item.currentTime()
    let output = item.outputs.compactMap { $0 as? AVPlayerItemVideoOutput }.first
    let buffer = output?.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    Task {
      let generator = AVAssetImageGenerator(asset: item.asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: 960, height: 960)
      generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
      generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
      let image: CGImage?
      if let buffer {
        let frame = CIImage(cvPixelBuffer: buffer)
        image = CIContext().createCGImage(frame, from: frame.extent)
      } else {
        image = try? await generator.image(at: time).image
      }
      let data = await Task.detached { image.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.9) } }.value
      await updateCover(id, data: data)
    }
  }
}

struct CoverActions: View {
  let id: String
  @Binding var picking: String?
  @EnvironmentObject private var store: LibraryStore
  var body: some View {
    Button { picking = id } label: { Label("Choose cover from photos", systemImage: "photo") }
    Button { Task { await store.updateCover(id, data: nil, reset: true) } } label: {
      Label("Restore default cover", systemImage: "arrow.counterclockwise")
    }
  }
}

private struct CoverPicker: ViewModifier {
  @Binding var picking: String?
  @State private var selection: PhotosPickerItem?
  @State private var target = ""
  @EnvironmentObject private var store: LibraryStore
  func body(content: Content) -> some View {
    content.photosPicker(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                         selection: $selection, matching: .images)
      .onChange(of: picking) { id in if let id { target = id } }
      .onChange(of: selection) { photo in
        guard let photo else { return }
        let id = picking ?? target
        selection = nil
        guard !id.isEmpty else { return }
        Task { await store.updateCover(id, data: try? await photo.loadTransferable(type: Data.self)) }
      }
  }
}

extension View {
  func coverPicker(_ picking: Binding<String?>) -> some View { modifier(CoverPicker(picking: picking)) }
}
