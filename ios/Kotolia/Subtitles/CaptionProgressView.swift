import SwiftUI

struct CaptionProgressView: View {
  var compact = false
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    let status = store.captionProgress
    let layers = status.layers(studio: store.subtitleSnapshot)
    let summary = store.stopping ? AppLanguage.text("Stopping…") :
      status.summary(studio: store.subtitleSnapshot, fallback: store.taskLabel)
    let value = status.fraction ?? (!status.streaming && store.progress > 0 ? min(1, store.progress) : nil)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        if value == nil { ProgressView().controlSize(.small) }
        Text(summary)
          .font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(compact ? 1 : 2)
          .minimumScaleFactor(0.8)
      }
      if !compact {
        if let layers { CaptionMeter(behind: layers.heardShare, amount: layers.translatedShare) }
        else if let value { CaptionMeter(amount: value) }
        if let layers, layers.translating {
          Text((store.cloudSession == nil ? "" : AppLanguage.text("Cloud") + " · ")
            + String(format: AppLanguage.text("Translated %@ of %@"), String(layers.translated), String(layers.required)))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).contentTransition(.numericText())
        }
      }
    }
    .animation(.smooth(duration: 0.35), value: layers?.translating)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("subtitles.progress")
  }
}

/// One line, two layers: pale for what was heard, coral for what can be read, like a film that buffers and plays.
struct CaptionMeter: View {
  var behind = 0.0
  let amount: Double

  var body: some View {
    GeometryReader { frame in
      ZStack(alignment: .leading) {
        Capsule().fill(.primary.opacity(0.14))
        layer(behind, in: frame.size).foregroundStyle(.primary.opacity(0.38))
        layer(amount, in: frame.size).foregroundStyle(Palette.coral)
      }
    }
    .frame(height: 4)
    .animation(.smooth(duration: 0.7), value: behind)
    .animation(.smooth(duration: 0.7), value: amount)
    .accessibilityHidden(true)
  }

  private func layer(_ share: Double, in size: CGSize) -> some View {
    Capsule().frame(width: share > 0 ? max(size.height, size.width * min(1, share)) : 0)
  }
}
