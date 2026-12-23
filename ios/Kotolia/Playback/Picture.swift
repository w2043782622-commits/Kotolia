import AVKit
import SwiftUI

final class PictureView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var video: AVPlayerLayer { layer as! AVPlayerLayer }
  var readiness: NSKeyValueObservation?
}

struct Picture: UIViewRepresentable {
  let player: AVPlayer
  let gravity: AVLayerVideoGravity

  var onReady: (() -> Void)?
  func makeUIView(context: Context) -> PictureView {
    let view = PictureView()
    if let onReady {
      view.readiness = view.video.observe(\.isReadyForDisplay, options: [.new]) { _, change in
        if change.newValue == true { DispatchQueue.main.async { onReady() } }
      }
    }
    return view
  }
  func updateUIView(_ view: PictureView, context: Context) {
    if view.video.player !== player { view.video.player = player }
    view.video.videoGravity = gravity
  }
}

/// What a full screen picture takes beyond the safe area. It stays in the middle of the screen and gives up
/// only what both sides give up, so a bar along one edge never pushes it aside.
struct PictureBleed: Shape {
  var edges = EdgeInsets()
  /// With nothing over the screen, the controls reach across the room kept for a hidden clock as well.
  var reach = EdgeInsets()

  init() {}
  init(_ safe: EdgeInsets, clear: Bool) {
    if clear { reach = EdgeInsets(top: 0, leading: -safe.leading, bottom: 0, trailing: -safe.trailing) }
    let side = min(safe.leading, safe.trailing), end = min(safe.top, safe.bottom)
    edges = EdgeInsets(top: safe.top - end, leading: safe.leading - side, bottom: safe.bottom - end, trailing: safe.trailing - side)
  }

  var padding: EdgeInsets { EdgeInsets(top: -edges.top, leading: -edges.leading, bottom: -edges.bottom, trailing: -edges.trailing) }
  /// From the middle of the safe area to the middle of the picture.
  var shift: CGFloat { (edges.trailing - edges.leading + reach.trailing - reach.leading) / 2 }

  func path(in rect: CGRect) -> Path {
    Path(CGRect(x: rect.minX - edges.leading, y: rect.minY - edges.top,
                width: rect.width + edges.leading + edges.trailing, height: rect.height + edges.top + edges.bottom))
  }
}
