import AVFoundation
import CoreImage
import SwiftUI

/// Use a small generated image for files. For HLS without a trick-play track,
/// seek a muted, paused item against the existing loopback cache only.
struct SeekCard: View {
  let preview: SeekPreview
  let item: AVPlayerItem?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var origin: CGImage?
  @State private var image: CGImage?
  @State private var still: AVPlayer?
  @State private var ready = false
  @State private var requests: AsyncStream<Int>.Continuation?

  private static let size = CGSize(width: 264, height: 148)
  private static let context = CIContext(options: [.cacheIntermediates: false])

  var body: some View {
    VStack(spacing: 4) {
      if let asset = item?.asset as? AVURLAsset, asset.url.isFileURL || asset.url.host == "127.0.0.1" {
        Color.black
          .frame(width: 132, height: 74)
          .overlay {
            if let origin {
              Image(decorative: origin, scale: 1).resizable().scaledToFit().opacity(0.62)
            } else {
              Image(systemName: "film").opacity(0.45)
            }
          }
          .overlay {
            ZStack {
              Color.black
              if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit().transition(.identity)
              } else if let still {
                Picture(player: still, gravity: .resizeAspect)
              }
            }
            .opacity(ready ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: ready)
          }
          .clipShape(RoundedRectangle(cornerRadius: 9))
          .accessibilityHidden(true)
          .task { await captureOrigin() }
          .task { await render(asset) }
          .onChange(of: preview.target / 500) { _ in requests?.yield(preview.target) }
          .onDisappear {
            requests?.finish()
            still?.currentItem?.cancelPendingSeeks()
            still?.replaceCurrentItem(with: nil)
            still = nil
          }
      }
      Text(preview.label).font(.subheadline.bold().monospacedDigit())
    }
    .padding(.horizontal, 10).padding(.vertical, 7)
    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
  }

  // Reuse the main player's video output without moving its playhead.
  private func captureOrigin() async {
    guard let item, let output = item.outputs.compactMap({ $0 as? AVPlayerItemVideoOutput }).first,
          let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return }
    let frame = CIImage(cvPixelBuffer: buffer)
    let snapshot = await Task.detached(priority: .userInitiated) { [size = Self.size, context = Self.context] in
      let scale = min(size.width / frame.extent.width, size.height / frame.extent.height)
      let small = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      return context.createCGImage(small, from: small.extent)
    }.value
    if !Task.isCancelled && !ready { origin = snapshot }
  }

  // Finish the first request even during a fast pan, then skip superseded targets.
  private func render(_ asset: AVURLAsset) async {
    let (stream, input) = AsyncStream<Int>.makeStream(bufferingPolicy: .bufferingNewest(1))
    requests = input
    input.yield(preview.target)
    let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
    if asset.url.isFileURL {
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = Self.size
      generator.requestedTimeToleranceBefore = tolerance
      generator.requestedTimeToleranceAfter = tolerance
      for await target in stream {
        let time = CMTime(value: Int64(target), timescale: 1000)
        guard let frame = try? await generator.image(at: time).image else { continue }
        guard !Task.isCancelled else { return }
        image = frame
        ready = true
      }
    } else {
      let copy = AVPlayerItem(asset: asset)
      copy.preferredForwardBufferDuration = 1
      copy.preferredMaximumResolution = Self.size
      let player = AVPlayer(playerItem: copy)
      player.isMuted = true
      still = player
      for await target in stream {
        let time = CMTime(value: Int64(target), timescale: 1000)
        let ok = await player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance)
        guard !Task.isCancelled else { return }
        if ok { ready = true }
      }
    }
  }
}
