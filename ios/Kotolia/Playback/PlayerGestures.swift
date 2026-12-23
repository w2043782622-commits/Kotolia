import SwiftUI

/// Use the playhead at touch-down, even when video or the user keeps moving.
struct SeekPreview: Equatable {
  let origin: Int
  let target: Int

  static func allowsPan(start: CGFloat, width: CGFloat, velocity: CGPoint) -> Bool {
    start > 22 && start < width - 22 && abs(velocity.x) > abs(velocity.y) * 1.35
  }

  init?(origin: Int, duration: Int, delta: CGFloat, width: CGFloat) {
    guard duration > 0, width.isFinite, width > 0, delta.isFinite else { return nil }
    self.origin = min(duration, max(0, origin))
    let span = min(120_000, min(duration, max(10_000, duration / 10)))
    let step = Double(span) * min(1, max(-1, delta / width))
    target = min(duration, max(0, self.origin + Int(step.rounded())))
  }

  var label: String {
    let sign = target < origin ? "−" : "+"
    return timeLabel(target) + "   " + sign + timeLabel(abs(target - origin))
  }
}

enum PictureTransform {
  static func offset(_ old: CGSize, focus: CGPoint, motion: CGSize, factor: CGFloat, zoom: CGFloat,
                     viewport: CGSize, aspect: CGFloat) -> CGSize {
    let w = viewport.width, h = viewport.height
    let fit = aspect.isFinite && aspect > 0
    let limitX = max(0, ((fit ? min(w, h * aspect) : w) * zoom - w) / 2)
    let limitY = max(0, ((fit ? min(h, w / aspect) : h) * zoom - h) / 2)
    let x = old.width * factor + focus.x * (1 - factor) + motion.width
    let y = old.height * factor + focus.y * (1 - factor) + motion.height
    return CGSize(width: min(limitX, max(-limitX, x)), height: min(limitY, max(-limitY, y)))
  }
}

/// UIKit arbitrates the discrete and continuous gestures on the unobstructed
/// picture only. A cancelled pan drops its preview without issuing a seek.
struct PlayerGestures: UIViewRepresentable {
  let time: Int
  let duration: Int
  let swipe: Bool
  let voiceOver: Bool
  let fullscreen: Bool
  let aspect: CGFloat
  let pinching: Bool
  let zoom: Double
  @Binding var offset: CGSize
  @Binding var preview: SeekPreview?
  @Binding var held: Bool
  @Binding var volume: Float
  @Binding var adjustment: String?
  let tap: () -> Void
  let doubleTap: (CGFloat) -> Void
  let seek: (Int) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeUIView(context: Context) -> UIView {
    let gestures = context.coordinator
    let view = UIView()
    view.isAccessibilityElement = true
    view.accessibilityIdentifier = "player.surface"
    view.accessibilityLabel = AppLanguage.text("Video")
    view.accessibilityTraits = [.image]
    let single = UITapGestureRecognizer(target: gestures, action: #selector(Coordinator.tap))
    let double = UITapGestureRecognizer(target: gestures, action: #selector(Coordinator.doubleTap))
    double.numberOfTapsRequired = 2
    single.require(toFail: double)
    let long = UILongPressGestureRecognizer(target: gestures, action: #selector(Coordinator.hold))
    long.minimumPressDuration = 0.4
    long.allowableMovement = 12
    let pan = UIPanGestureRecognizer(target: gestures, action: #selector(Coordinator.pan))
    pan.maximumNumberOfTouches = 1
    view.isMultipleTouchEnabled = true
    for gesture in [single, double, long, pan] {
      gesture.delegate = gestures
      view.addGestureRecognizer(gesture)
    }
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    context.coordinator.owner = self
    if !fullscreen { context.coordinator.restoreBrightness() }
  }
  static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) { coordinator.restoreBrightness() }

  @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    var owner: PlayerGestures
    private var origin = 0
    private var start: CGFloat = 0
    private var moving = false
    private var vertical = false
    private var baseline: CGFloat = 0
    private var brightness: CGFloat?
    private weak var screen: UIScreen?

    func restoreBrightness() {
      if let brightness { screen?.brightness = brightness }
      brightness = nil
    }
    private var cancelledSeek = false

    init(_ owner: PlayerGestures) { self.owner = owner }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      if gesture is UIPanGestureRecognizer {
        if gesture.numberOfTouches > 0 {
          cancelledSeek = true
          owner.preview = nil
          return false
        }
        cancelledSeek = false
        moving = owner.fullscreen && owner.zoom > 1
        guard owner.fullscreen || (owner.swipe && owner.duration > 0) else { return false }
        start = touch.location(in: gesture.view).x
        origin = owner.time
      }
      return !owner.voiceOver
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
      guard let pan = gesture as? UIPanGestureRecognizer, let view = pan.view else { return true }
      let velocity = pan.velocity(in: view)
      vertical = !moving && owner.fullscreen && start > 22 && start < view.bounds.width - 22 &&
        abs(velocity.y) > abs(velocity.x) * 1.25
      return !owner.held && !cancelledSeek && (moving || vertical ||
        (owner.swipe && owner.duration > 0 && SeekPreview.allowsPan(start: start, width: view.bounds.width, velocity: velocity)))
    }

    @objc func tap() { owner.tap() }

    @objc func doubleTap(_ sender: UITapGestureRecognizer) {
      guard let view = sender.view else { return }
      owner.doubleTap(sender.location(in: view).x / max(1, view.bounds.width))
    }

    @objc func hold(_ sender: UILongPressGestureRecognizer) {
      owner.held = !owner.pinching && (sender.state == .began || sender.state == .changed)
    }

    @objc func pan(_ sender: UIPanGestureRecognizer) {
      guard let view = sender.view, !cancelledSeek, !owner.pinching else { owner.preview = nil; owner.adjustment = nil; return }
      if vertical, let display = view.window?.windowScene?.screen {
        guard sender.state == .began || sender.state == .changed else { owner.adjustment = nil; return }
        let light = start < view.bounds.midX
        if sender.state == .began {
          baseline = light ? display.brightness : CGFloat(owner.volume)
          if light && brightness == nil { brightness = baseline; screen = display }
        }
        let value = min(1, max(0, baseline - sender.translation(in: view).y / max(1, view.bounds.height)))
        if light { display.brightness = max(0.01, value) }
        else { owner.volume = Float(value) }
        owner.adjustment = (light ? AppLanguage.text("Brightness") : AppLanguage.text("Volume")) +
          "  " + Double(value).formatted(.percent.precision(.fractionLength(0)))
        return
      }
      if moving {
        guard sender.state == .began || sender.state == .changed else { return }
        let delta = sender.translation(in: view)
        sender.setTranslation(.zero, in: view)
        owner.offset = PictureTransform.offset(owner.offset, focus: .zero,
          motion: CGSize(width: delta.x, height: delta.y), factor: 1, zoom: owner.zoom,
          viewport: view.bounds.size, aspect: owner.aspect)
        return
      }
      let preview = SeekPreview(origin: origin, duration: owner.duration,
                                delta: sender.translation(in: view).x, width: view.bounds.width)
      switch sender.state {
      case .began, .changed:
        owner.preview = preview
      case .ended:
        owner.preview = nil
        if let preview, preview.target != origin { owner.seek(preview.target) }
      default:
        owner.preview = nil
      }
    }
  }
}

/// Observe both fingers even when the first lands on a sibling playback control.
/// Only gestures within the active full-screen picture are eligible.
struct PicturePinch: UIViewRepresentable {
  struct Delta {
    let scale: CGFloat
    let focus: CGPoint
    let motion: CGSize
    let size: CGSize
  }
  let update: (Delta?) -> Void

  final class Region: UIView, UIGestureRecognizerDelegate {
    var update: ((Delta?) -> Void)?
    private var previous: CGPoint?
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(changed))

    override func didMoveToWindow() {
      super.didMoveToWindow()
      pinch.view?.removeGestureRecognizer(pinch)
      pinch.delegate = self
      window?.addGestureRecognizer(pinch)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      !UIAccessibility.isVoiceOverRunning && bounds.contains(touch.location(in: self))
    }

    @objc private func changed() {
      guard pinch.numberOfTouches >= 2, pinch.state == .began || pinch.state == .changed else {
        previous = nil
        update?(nil)
        return
      }
      let point = pinch.location(in: self)
      let last = previous ?? point
      previous = point
      let delta = Delta(scale: pinch.scale,
                        focus: CGPoint(x: last.x - bounds.midX, y: last.y - bounds.midY),
                        motion: CGSize(width: point.x - last.x, height: point.y - last.y), size: bounds.size)
      pinch.scale = 1
      update?(delta)
    }
  }

  func makeUIView(context: Context) -> Region {
    let view = Region()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: Region, context: Context) { view.update = update }
}
