import Foundation

enum CaptionOperation {
  case recognize, originalOnly, bilingual, regenerate, translate

  var generatesTimeline: Bool {
    switch self {
    case .recognize, .originalOnly, .bilingual: return true
    case .regenerate, .translate: return false
    }
  }

  var allowsAutoTranslation: Bool { self == .recognize }

  static func playback(regenerating: Bool, bilingual: Bool, local: Bool, automatic: Bool) -> Self {
    if regenerating { return .regenerate }
    if bilingual { return .bilingual }
    // A manual online request for original subtitles must stay original-only.
    if !local && !automatic { return .originalOnly }
    return .recognize
  }
}

/// A single writer publishes the job flags and both progress layers to the library.
struct CaptionTask {
  enum Input { case idle, preparing, listening, inference }
  var input = Input.idle
  var media = ""
  var generating = false
  var following = false
  var progress = CaptionProgress()
  var cloud: CloudSession?
  // Connection changes are private to the worker and should not invalidate the view tree.
  private final class Reader { var current: WindowAttempt? }
  private let reader = Reader()
  var attempt: WindowAttempt? {
    get { reader.current }
    nonmutating set { reader.current = newValue }
  }

  init(input: Input = .idle, media: String = "", generating: Bool = false, following: Bool = false) {
    self.input = input
    self.media = media
    self.generating = generating
    self.following = following
  }
}

/// A new identity for every reader, including retries of the same window.
@MainActor
final class WindowAttempt {
  let token = UUID().uuidString
  let window: CaptionWindow
  var client: URLSession?
  private(set) var interrupted = false
  private var ready: (() -> Void)?

  init(_ window: CaptionWindow, ready: (() -> Void)? = nil) {
    self.window = window
    self.ready = ready
  }

  func interrupt(at position: Int) -> Bool {
    guard !interrupted, !window.contains(position) else { return false }
    stop()
    return true
  }

  func stop() {
    interrupted = true
    ready = nil
    client?.invalidateAndCancel()
  }

  func confirm(_ end: Int) {
    guard end == window.end, !interrupted else { return }
    let publish = ready
    ready = nil
    publish?()
  }
}
