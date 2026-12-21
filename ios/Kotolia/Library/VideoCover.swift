import AVFoundation
import SwiftUI

struct CoverOpening {
  let source: CoverPosition
  let image: UIImage
  let frame: CGRect
  let featured: Bool
}

// Scrolling updates only the recorded coordinates, never the library's view state.
final class CoverPosition {
  var frame = CGRect.zero
}

struct VideoCover: View {
  let item: Record
  var expanded = false
  var aspectRatio: CGFloat = 16 / 9
  var featured = false
  @EnvironmentObject private var store: LibraryStore
  @State private var frame: UIImage?
  private static let cache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 48
    return cache
  }()
  private static func cacheKey(_ item: Record, revision: Int, featured: Bool) -> String {
    item.identifier + item.s("path") + item.s("reference") + ":" + String(revision) + (featured ? ":featured" : "")
  }

  static func opening(_ item: Record, revision: Int, position: CoverPosition, featured: Bool = false) -> CoverOpening? {
    guard !position.frame.isEmpty,
          let image = cache.object(forKey: cacheKey(item, revision: revision, featured: featured) as NSString)
    else { return nil }
    return CoverOpening(source: position, image: image, frame: position.frame, featured: featured)
  }

  var body: some View {
    let key = Self.cacheKey(item, revision: store.coverRevision, featured: featured)
    let hue = Double(item.collectionID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }) / 360
    Group {
      if featured {
        Color.clear
      } else {
        Color.clear.aspectRatio(aspectRatio, contentMode: .fit)
          .frame(width: expanded ? nil : 96, height: expanded ? nil : 60)
      }
    }
      .overlay {
        LinearGradient(colors: [Color(hue: hue, saturation: 0.46, brightness: 0.56),
                                Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1),
                                      saturation: 0.66, brightness: 0.28)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
      }
      .overlay {
        if let frame {
          Image(uiImage: frame).resizable().scaledToFill().accessibilityLabel("Video thumbnail")
        } else {
          Image(systemName: item.s("kind") == "online_stream" ? "globe" : "play.fill")
            .font(.title2).foregroundStyle(.white.opacity(0.85))
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: featured ? 0 : expanded ? 14 : 10, style: .continuous))
    .task(id: key) {
      frame = Self.cache.object(forKey: key as NSString)
      guard frame == nil else { return }
      let id = item.identifier
      let (image, timestamp) = await Task.detached(priority: .utility) {
        let image = UIImage(contentsOfFile: CoverFiles.file(id, "jpg").path)
        let stamp = try? String(contentsOf: CoverFiles.file(id, "time"), encoding: .utf8)
        return (image, stamp.flatMap(Double.init))
      }.value
      guard !Task.isCancelled else { return }
      if let image {
        Self.cache.setObject(image, forKey: key as NSString)
        frame = image
        return
      }
      guard item.s("kind") != "online_stream" else { return }
      let handle = item.s("reference")
      let original: OriginalVideo?
      if handle.isEmpty { original = nil }
      else {
        guard let video = try? await Task.detached(priority: .utility, operation: {
          try OriginalVideo.resolve(handle).video
        }).value else { return }
        original = video
      }
      defer { withExtendedLifetime(original) {} }
      let url = original?.url ?? Core.root.appending(path: item.s("path"))
      let asset = AVURLAsset(url: url)
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = featured ? CGSize(width: 960, height: 960) : CGSize(width: 320, height: 180)
      let duration = (try? await asset.load(.duration).seconds) ?? 0
      let preferred = timestamp.map { $0 / 1000 } ?? min(30, duration * 0.1)
      let seconds = duration.isFinite ? max(0, min(duration, preferred)) : 0
      for offset in [seconds, 0] {
        guard !Task.isCancelled else { return }
        let time = CMTime(seconds: offset, preferredTimescale: 600)
        if let result = try? await generator.image(at: time), !Task.isCancelled {
          let image = UIImage(cgImage: result.image)
          Self.cache.setObject(image, forKey: key as NSString)
          frame = image
          break
        }
      }
    }
  }
}

struct SeriesArtwork: View {
  let id: String
  var featured = false
  @EnvironmentObject private var store: LibraryStore
  @State private var image: UIImage?

  var body: some View {
    Color.clear.overlay {
      if let image, store.seriesArtwork.contains(id) {
        Image(uiImage: image).resizable().scaledToFill()
      }
    }.clipShape(RoundedRectangle(cornerRadius: featured ? 0 : 14))
      .allowsHitTesting(false)
      .task(id: id + String(store.coverRevision)) {
        guard store.seriesArtwork.contains(id) else { image = nil; return }
        let loaded = await Task.detached(priority: .utility) {
          UIImage(contentsOfFile: CoverFiles.file(id, "jpg").path)
        }.value
        if !Task.isCancelled { image = loaded }
      }
  }
}
