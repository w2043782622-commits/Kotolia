import SwiftUI

/// The rail and thumb share a single interaction. A cancelled drag never seeks.
struct PlaybackSlider: UIViewRepresentable {
  let position: Int
  let duration: Int
  @Binding var drag: Double?
  let seek: (Int) -> Void

  func makeUIView(context: Context) -> Rail {
    let rail = Rail()
    let slider = rail.slider
    slider.accessibilityLabel = AppLanguage.text("Playback progress")
    slider.accessibilityIdentifier = "player.timeline"
    slider.minimumTrackTintColor = .white
    slider.maximumTrackTintColor = .clear
    slider.semanticContentAttribute = .forceLeftToRight
    slider.isUserInteractionEnabled = false
    rail.addSubview(slider)
    return rail
  }

  func updateUIView(_ rail: Rail, context: Context) {
    rail.slider.maximumValue = Float(duration)
    if drag == nil { rail.slider.value = Float(position) }
    rail.preview = { drag = $0.map(Double.init) }
    rail.slider.commit = { seek(Int($0)) }
    // Announce the committed playhead, independent of the preview thumb.
    rail.slider.accessibilityValue = timeLabel(position)
  }

  final class Slider: UISlider {
    var commit: ((Float) -> Void)?
    // The rail takes the touches, which must not make the slider sound switched off to VoiceOver.
    override var accessibilityTraits: UIAccessibilityTraits {
      get { .adjustable }
      set {}
    }
    override func accessibilityIncrement() { commit?(min(maximumValue, value + 10_000)) }
    override func accessibilityDecrement() { commit?(max(0, value - 10_000)) }
  }

  // UISlider can begin tracking a rail tap without sending endTracking.
  // Own the full touch sequence and leave drawing and VoiceOver to the slider.
  final class Rail: UIView {
    let slider = Slider()
    var preview: ((Float?) -> Void)?

    override func layoutSubviews() {
      super.layoutSubviews()
      slider.frame = bounds
    }

    private func target(_ touch: UITouch) -> Float {
      let track = slider.trackRect(forBounds: slider.bounds)
      let start = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: slider.minimumValue).midX
      let end = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: slider.maximumValue).midX
      let fraction = (touch.location(in: slider).x - start) / max(1, end - start)
      return Float(min(1, max(0, fraction))) * slider.maximumValue
    }

    private func move(_ touches: Set<UITouch>) {
      guard let touch = touches.first else { return }
      slider.value = target(touch)
      preview?(slider.value)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { move(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { move(touches) }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
      let value = touches.first.map(target) ?? slider.value
      preview?(nil)
      slider.commit?(value)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { preview?(nil) }
  }
}
