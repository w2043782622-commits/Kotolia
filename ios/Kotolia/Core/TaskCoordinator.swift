import Foundation

enum LibraryTask: CaseIterable { case importing, copying, models, inference, watch, cloud }
enum TaskPhase { case idle, preparing, running, cancelling, finishing }
enum TaskOutcome: Equatable { case succeeded, cancelled, failed(code: String?) }

/// A run's identity survives cancellation until both the worker and the stop request return.
final class TaskRun {
  let kind: LibraryTask
  let media: String
  let revision: Int
  var worker: Task<Void, Never>?
  var cancellation: Task<Void, Never>?

  init(kind: LibraryTask, media: String, revision: Int) {
    self.kind = kind
    self.media = media
    self.revision = revision
  }

  func matches(_ id: String, _ version: Int) -> Bool { media == id && revision == version }
  var captions: Bool { kind == .watch || kind == .inference || kind == .cloud }
  var usesCore: Bool { kind != .cloud }
}

/// Mutated by the main actor. The owning store publishes changes as a single value.
struct TaskCoordinator {
  private(set) var owner: TaskRun?
  private(set) var phase = TaskPhase.idle
  private(set) var lastOutcome: TaskOutcome?
  var label = ""
  var progress = 0.0
  var busy: Bool { owner != nil }
  var stopping: Bool { phase == .cancelling || owner?.cancellation != nil }

  // A reader may start after the selection has already changed, including A -> B -> A.
  func ownsSelection(_ media: String, _ revision: Int) -> Bool {
    owner?.matches(media, revision) == true
  }

  mutating func begin(_ kind: LibraryTask, media: String, revision: Int, label: String) -> TaskRun? {
    guard !busy else { return nil }
    let run = TaskRun(kind: kind, media: media, revision: revision)
    owner = run
    self.label = label
    progress = 0
    phase = .preparing
    return run
  }

  mutating func started(_ run: TaskRun) {
    if owner === run, phase == .preparing { phase = .running }
  }

  mutating func stop() -> TaskRun? {
    guard phase == .preparing || phase == .running else { return nil }
    phase = .cancelling
    return owner
  }

  mutating func finishing(_ run: TaskRun, _ result: TaskOutcome) {
    guard owner === run, phase != .finishing else { return }
    lastOutcome = phase == .cancelling ? .cancelled : result
    phase = .finishing
  }

  mutating func release(_ run: TaskRun) {
    guard owner === run, phase == .finishing else { return }
    run.worker = nil
    run.cancellation = nil
    label = ""
    owner = nil
    phase = .idle
  }
}
