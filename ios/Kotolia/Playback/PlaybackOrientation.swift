import SwiftUI

/// iOS 27 consults each scene. Older systems ask the app delegate for a window's mask.
final class PlaybackAppDelegate: NSObject, UIApplicationDelegate {
  func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                   options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    let config = UISceneConfiguration(name: nil, sessionRole: session.role)
    if #available(iOS 27, *), session.role == .windowApplication {
      config.delegateClass = PlaybackSceneDelegate.self
    }
    return config
  }

  func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
    PlaybackOrientation.mask(for: window?.windowScene)
  }
}

@available(iOS 27, *)
private final class PlaybackSceneDelegate: NSObject, UIWindowSceneDelegate {
  func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
    PlaybackOrientation.mask(for: windowScene)
  }
}

enum ScreenDirection: String, CaseIterable {
  case video, system, landscape, portrait

  static let key = "fullscreenDirection"

  static func saved(in defaults: UserDefaults = .standard) -> Self {
    if let value = defaults.string(forKey: key), let choice = Self(rawValue: value) { return choice }
    return (defaults.object(forKey: "autoRotateFullscreen") as? Bool) == false ? .system : .video
  }

  static func rotated(from current: UIInterfaceOrientation) -> Self? {
    if current.isLandscape { return .portrait }
    if current.isPortrait { return .landscape }
    return nil
  }

  var title: String {
    switch self {
    case .system: AppLanguage.text("Follow system")
    case .video: AppLanguage.text("Match video")
    case .landscape: AppLanguage.text("Landscape")
    case .portrait: AppLanguage.text("Portrait")
    }
  }

  func mask(for video: CGSize) -> UIInterfaceOrientationMask? {
    switch self {
    case .system: nil
    case .video: VideoOrientation.preferred(for: video)
    case .landscape: .landscape
    case .portrait: .portrait
    }
  }
}

enum VideoOrientation {
  static func preferred(for video: CGSize) -> UIInterfaceOrientationMask? {
    guard video.width.isFinite, video.height.isFinite, video.width > 0, video.height > 0 else { return nil }
    if video.width > video.height * 1.05 { return .landscape }
    if video.height > video.width * 1.05 { return .portrait }
    return nil
  }

  static func mask(_ orientation: UIInterfaceOrientation) -> UIInterfaceOrientationMask? {
    switch orientation {
    case .portrait: return .portrait
    case .portraitUpsideDown: return .portraitUpsideDown
    case .landscapeLeft: return .landscapeLeft
    case .landscapeRight: return .landscapeRight
    default: return nil
    }
  }
}

@MainActor
final class PlaybackOrientation: ObservableObject {
  private static let sessions = NSMapTable<UIWindowScene, PlaybackOrientation>.weakToWeakObjects()
  private weak var window: UIWindow?
  private var previous: UIInterfaceOrientationMask?
  @Published private var lock: UIInterfaceOrientationMask?
  @Published private(set) var direction: ScreenDirection = .system
  private(set) var pending: ScreenDirection?
  private var preferred: UIInterfaceOrientationMask?
  private var revision = 0
  var locked: Bool { lock != nil }

  static func mask(for scene: UIWindowScene?) -> UIInterfaceOrientationMask {
    if let scene, let owner = sessions.object(forKey: scene) { return owner.lock ?? owner.preferred ?? .all }
    return .all
  }

  func attach(_ window: UIWindow) {
    guard self.window !== window, let scene = window.windowScene else { return }
    self.window = window
    Self.sessions.setObject(self, forKey: scene)
  }

  private var fullWindow: UIWindowScene? {
    guard let window, let scene = window.windowScene, scene.activationState == .foregroundActive,
          abs(window.bounds.width - scene.screen.bounds.width) < 1,
          abs(window.bounds.height - scene.screen.bounds.height) < 1,
          UIApplication.shared.connectedScenes.filter({ $0.activationState == .foregroundActive }).count == 1
    else { return nil }
    if #available(iOS 26, *), scene.effectiveGeometry.isInteractivelyResizing { return nil }
    return scene
  }

  // Direct fullscreen can precede both window attachment and the first video frame.
  func enterFullscreen(defaultDirection: ScreenDirection, video: CGSize) {
    let choice = direction == .system ? defaultDirection : direction
    pending = choice == .system ? nil : choice
    applyPending(video: video)
  }

  func applyPending(video: CGSize) {
    guard let pending, !locked else { return }
    if pending == .video && !(video.width > 0 && video.height > 0) { return }
    choose(pending, video: video)
  }

  func rotate(rejected: @escaping () -> Void) {
    guard let scene = fullWindow, let choice = ScreenDirection.rotated(from: scene.effectiveGeometry.interfaceOrientation),
          choose(choice, video: .zero, rejected: rejected) else { rejected(); return }
  }

  @discardableResult
  func choose(_ choice: ScreenDirection, video: CGSize, rejected: @escaping () -> Void = {}) -> Bool {
    guard !locked, let scene = fullWindow,
          let current = VideoOrientation.mask(scene.effectiveGeometry.interfaceOrientation) else { return false }
    pending = nil
    if previous == nil { previous = current }
    revision += 1
    let expected = revision
    direction = choice
    preferred = choice.mask(for: video)
    window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    guard let requested = preferred, !requested.contains(current) else { return true }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: requested)) { [weak self] _ in
      guard let self, self.revision == expected else { return }
      self.preferred = nil
      self.direction = .system
      self.window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
      rejected()
    }
    return true
  }

  func toggleLock() -> Bool {
    if locked {
      lock = nil
    } else {
      guard let scene = fullWindow, let current = VideoOrientation.mask(scene.effectiveGeometry.interfaceOrientation)
      else { return false }
      lock = current
    }
    window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    return true
  }

  func leave(restore: Bool) {
    revision += 1
    pending = nil
    lock = nil
    preferred = nil
    direction = .system
    window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    defer { previous = nil }
    guard restore, let previous, let scene = fullWindow,
          VideoOrientation.mask(scene.effectiveGeometry.interfaceOrientation) != previous else { return }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: previous)) { _ in }
  }
}

struct PlaybackWindow: UIViewRepresentable {
  let orientation: PlaybackOrientation

  final class Locator: UIView {
    weak var orientation: PlaybackOrientation?
    override func didMoveToWindow() {
      super.didMoveToWindow()
      if let window { orientation?.attach(window) }
    }
  }

  func makeUIView(context: Context) -> Locator {
    let locator = Locator()
    locator.orientation = orientation
    locator.isUserInteractionEnabled = false
    return locator
  }

  func updateUIView(_ uiView: Locator, context: Context) {}
}
