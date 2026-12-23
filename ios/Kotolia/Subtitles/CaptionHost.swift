import Foundation

/// Recognition and translation workers follow one selection through its session, task and clock.
@MainActor
protocol CaptionHost: ModelHost, CaptionInput, CaptionRuntime {
  var subtitles: SubtitleSession { get set }
  var captionTask: CaptionTask { get set }
  var cloudFailures: CloudFailures { get set }
  var playbackCaptions: PlaybackCaptions { get }
  var autoOffer: [ModelRecord] { get set }
  var previousWebRun: String? { get set }
  var webAudio: WebCapture? { get }
  var captionPosition: Int { get }
  func beginCaptions(_ operation: CaptionOperation, follow: Bool)
  func finishCaptions()
  func prepareTranslation(_ key: String, session: String) -> (String, Int)
}

extension CaptionHost {
  var subtitleRevision: Int { subtitles.reads.revision }
  var subtitleSnapshot: SubtitleSnapshot { subtitles.snapshot }
  var subtitleVersion: SubtitleVersion { subtitles.snapshot.version }
  var timeline: SubtitleTimeline { subtitles.snapshot.timeline }
  var sourceTracks: [SubtitleTrack] { subtitles.sourceTracks }
  var pictureTrack: String { subtitles.pictureTrack }
  var pictureCues: [Record] { subtitles.pictureCues }

  var captionProgress: CaptionProgress {
    get { captionTask.progress }
    set { captionTask.progress = newValue }
  }
  var cloudSession: CloudSession? {
    get { captionTask.cloud }
    set { captionTask.cloud = newValue }
  }
  var inferring: Bool { captionTask.input == .inference }
  var listening: Bool { captionTask.input == .listening }
  var following: Bool { captionTask.following }
  var generating: Bool { captionTask.generating }
  /// The current task still belongs to the selected video and subtitle revision.
  var captionActive: Bool {
    !id.isEmpty && captionTask.media == id && tasks.ownsSelection(id, subtitleRevision) &&
      (listening || inferring || cloudSession?.mediaID == id)
  }

  var taskRunning: Bool { tasks.busy }
  var stopping: Bool { tasks.stopping }
  var taskLabel: String {
    get { tasks.label }
    set { tasks.label = newValue }
  }
  var hasActiveTask: Bool { taskRunning || subtitles.choosingTrack || (selectedMedia != nil && !subtitleSnapshot.isLoaded) }
  var canAutoTranslate: Bool {
    autoTranslate && !subtitleVersion.translationPaused
      && (!cloudEnabled || cloudFailures.count(run: subtitleVersion.run, target: translationTarget) == 0)
  }

  var webLive: Bool { selectedMedia?.live == true }
  var webCaptionSource: String { selectedMedia?.webCaptionSource ?? "" }

  func prepareTranslation(_ key: String) -> (String, Int) {
    prepareTranslation(key, session: UUID().uuidString)
  }
}
