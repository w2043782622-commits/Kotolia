import SwiftUI
import WebKit

/// The page owns the controls. Only fullscreen gestures and transient feedback
/// need a native view. Settings and requests are consumed by a fresh media scan.
struct WebPlayerControls: View {
  @ObservedObject var page: BrowserPage
  let id: Int
  let insets: EdgeInsets
  @Environment(\.scenePhase) private var scene
  @State private var zoomPercent = 100
  @State private var pinching = false
  @State private var levels = false
  @State private var adjustment: String?

  private func follow() async {
    guard scene == .active else { return }
    while !Task.isCancelled {
      let raw = try? await page.web.evaluateJavaScript("document[Symbol.for('kotolia.inline')]?.nativeStatus(\(id))")
      guard !Task.isCancelled else { return }
      let hint = (raw as? Record)?.n("zoomHint") ?? 0
      let adjustable = (raw as? Record)?.n("levels") == 1
      if levels != adjustable { levels = adjustable }
      pinching = (50...250).contains(hint)
      if pinching { zoomPercent = hint }
      if (raw as? Record)?.n("scan") == 1 { await page.scan() }
      try? await Task.sleep(for: .milliseconds(pinching ? 24 : raw == nil ? 180 : 85))
    }
  }

  var body: some View {
    Color.clear.allowsHitTesting(false)
      .background {
        if page.info.n("expanded") == 1 && page.playbackMenu == nil {
          PicturePinch { delta in page.pinch(layer: id, delta: delta) }
          PictureLevels(enabled: levels && !pinching) { adjustment = $0 }
        }
      }
      .overlay(alignment: .top) {
        if page.info.n("expanded") == 1 {
          ZoomFeedback(percent: zoomPercent, pinching: pinching).padding(.top, insets.top)
          if let adjustment { LevelFeedback(text: adjustment).padding(.top, insets.top) }
        }
      }
      .task(id: scene) { await follow() }
  }
}
