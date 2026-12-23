import AVFAudio
import MediaPlayer
import SwiftUI

/// Vertical drags over a full-screen web video: brightness on the left, volume on the right.
/// The page cannot change either, so the gesture is recognized above it.
struct PictureLevels: UIViewRepresentable {
  let enabled: Bool
  let update: (String?) -> Void

  final class Region: UIView, UIGestureRecognizerDelegate {
    var enabled = false
    var update: ((String?) -> Void)?
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(changed))
    // Web media follows the system volume, which only this system view may set.
    private let volume = MPVolumeView(frame: CGRect(x: -4000, y: -4000, width: 100, height: 40))
    private var start = CGPoint.zero
    private var touched: TimeInterval = 0
    private var baseline: CGFloat = 0
    private var brightness: CGFloat?
    private weak var screen: UIScreen?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      pan.view?.removeGestureRecognizer(pan)
      guard let window else { restore(); return }
      if volume.superview == nil { addSubview(volume) }
      pan.delegate = self
      pan.maximumNumberOfTouches = 1
      window.addGestureRecognizer(pan)
    }

    func restore() {
      if let brightness { screen?.brightness = brightness }
      brightness = nil
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard enabled, !UIAccessibility.isVoiceOverRunning else { return false }
      if gesture.numberOfTouches == 0 {
        start = touch.location(in: self)
        touched = ProcessInfo.processInfo.systemUptime
      }
      // Leave the system edges and the playback controls along both long sides alone.
      return bounds.insetBy(dx: 24, dy: 56).contains(start)
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
      guard gesture === pan else { return super.gestureRecognizerShouldBegin(gesture) }
      let velocity = pan.velocity(in: self)
      // A finger that rests first is holding for a faster speed.
      return enabled && ProcessInfo.processInfo.systemUptime - touched < 0.4 && abs(velocity.y) > abs(velocity.x) * 1.25
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func changed() {
      guard pan.state == .began || pan.state == .changed, let display = window?.windowScene?.screen else {
        update?(nil)
        return
      }
      let light = start.x < bounds.midX
      if pan.state == .began {
        baseline = light ? display.brightness : CGFloat(AVAudioSession.sharedInstance().outputVolume)
        if light && brightness == nil { brightness = baseline; screen = display }
      }
      let value = min(1, max(0, baseline - pan.translation(in: self).y / max(1, bounds.height)))
      if light { display.brightness = max(0.01, value) }
      else { volume.subviews.compactMap { $0 as? UISlider }.first?.value = Float(value) }
      update?((light ? AppLanguage.text("Brightness") : AppLanguage.text("Volume")) + "  "
        + Double(value).formatted(.percent.precision(.fractionLength(0))))
    }
  }

  func makeUIView(context: Context) -> Region {
    let view = Region()
    view.isUserInteractionEnabled = false
    view.clipsToBounds = true
    return view
  }

  func updateUIView(_ view: Region, context: Context) {
    view.enabled = enabled
    view.update = update
  }

  static func dismantleUIView(_ view: Region, coordinator: ()) { view.restore() }
}
