import Foundation
import KotoliaAudio

/// One queue per VOD task. The native scheduler only sees times and completion events.
final class CaptionScheduler {
  private let handle: OpaquePointer
  private let windows: [CaptionWindow]

  init(_ windows: [CaptionWindow]) throws {
    self.windows = windows
    let boundaries = windows.flatMap { [Int64($0.start), Int64($0.end)] }
    guard let count = Int32(exactly: windows.count), let queue = kt_schedule_create(boundaries, count) else {
      throw Problem(AppLanguage.text("The video changed. Download it again."))
    }
    handle = queue
  }

  deinit { kt_schedule_destroy(handle) }

  struct Choice {
    let index: Int32
    let window: CaptionWindow
    let deferPast: Bool
    let nextEnd: Int
  }

  func next(at position: Int, interrupted: Bool) -> Choice? {
    let result = kt_schedule_pick(handle, Int64(position), interrupted ? 1 : 0)
    guard result.index >= 0 else { return nil }
    return Choice(index: result.index, window: windows[Int(result.index)],
                  deferPast: result.defer_past != 0, nextEnd: Int(result.next_end))
  }

  @discardableResult
  func commit(_ choice: Choice, _ result: WindowResult) -> Int32 {
    let completed = result.completed.map { Int64($0) }
    return kt_schedule_commit(handle, choice.index, result.deferred ? 1 : 0, completed, Int32(completed.count))
  }
}
