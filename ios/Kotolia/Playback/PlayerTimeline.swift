import AVKit
import SwiftUI

/// The seek bar with cached video and finished subtitles drawn on its track.
struct PlayerTimeline: View {
  @EnvironmentObject private var store: LibraryStore
  let player: AVPlayer
  let time: Int
  let duration: Int
  @Binding var options: PlaybackOptions
  @Binding var state: PlayerControlState
  @Binding var drag: Double?
  let seek: (Int) -> Void

  private var speed: Double { options.speed }

  var body: some View {
    HStack(spacing: 10) {
      Text(timeLabel(Int(drag ?? Double(time))))
      PlaybackSlider(position: time, duration: duration, drag: $drag) { target in
        seek(target)
        state.revision += 1
      }.frame(height: 44)
        .background {
          TimelineView(.periodic(from: .now, by: 0.5)) { _ in coverage.padding(.horizontal, 8) }
        }
      Text(timeLabel(duration))
      QuickPlaybackSpeed(rate: speed) {
        let rates = [0.75, 1, 1.25, 1.5, 2, 3]
        options.speed = rates[((rates.firstIndex(of: speed) ?? -1) + 1) % rates.count]
        state.revision += 1
      }
    }.monospacedDigit().font(.caption.weight(.medium)).lineLimit(1)
      .padding(.horizontal, 16).frame(height: 44)
  }

  private var coverage: some View {
    let source = store.selectedMedia?.url
    let cached = store.saving.flatMap { $0.source.absoluteString == source ? $0.downloaded : nil } ?? []
    let local = store.selectedMedia?.stream != true
    let buffered = player.currentItem?.loadedTimeRanges.map { $0.timeRangeValue } ?? []
    let captions = store.subtitleSnapshot.captionRanges
    // The system slider owns the thumb and played fill above this track.
    return Canvas { context, size in
      func span(_ start: Double, _ end: Double, in path: inout Path) {
        guard start.isFinite, end.isFinite, duration > 0 else { return }
        let scale = size.width / Double(duration)
        let x = max(0, start) * scale, right = min(size.width, end * scale)
        if x < right { path.addRect(CGRect(x: x, y: 0, width: right - x, height: size.height)) }
      }
      var video = Path(), subtitles = Path()
      if local { span(0, Double(duration), in: &video) }
      for range in buffered { span(range.start.seconds * 1000, range.end.seconds * 1000, in: &video) }
      for row in cached { span(Double(row.n("start")), Double(row.n("end")), in: &video) }
      for row in captions { span(Double(row.n("start")), Double(row.n("end")), in: &subtitles) }
      context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.267)))
      context.fill(video, with: .color(Color(white: 0.467)))
      context.fill(subtitles, with: .color(Color(white: 0.667)))
      context.clip(to: video)
      context.fill(subtitles, with: .color(Color(white: 0.867)))
    }.frame(height: 6).clipShape(Capsule()).allowsHitTesting(false)
  }
}

struct QuickPlaybackSpeed: View {
  let rate: Double
  let cycle: () -> Void
  var body: some View {
    Button(action: cycle) {
      Text(rate.formatted() + "×").font(.caption.monospacedDigit().weight(.semibold))
        .fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }.accessibilityLabel("Playback speed").accessibilityValue(rate.formatted() + "×")
  }
}
