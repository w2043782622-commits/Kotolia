import SwiftUI

/// One line of the script. The spoken one steps forward into the light, the rest wait in the dark.
struct CueRow<Actions: View>: View, Equatable {
  let row: Record
  let start: Int
  let words: CueText
  let mode: String
  let current: Bool
  let named: Bool
  let browsing: Bool
  /// What the line's menu depends on besides the line itself.
  let options: [Bool]
  let play: () -> Void
  @ViewBuilder let actions: () -> Actions
  @Environment(\.accessibilityReduceMotion) private var still

  /// The clock of the film redraws the script several times a second, and a line has nothing to say about that.
  static func == (left: CueRow, right: CueRow) -> Bool {
    left.current == right.current && left.browsing == right.browsing && left.mode == right.mode && left.start == right.start &&
      left.named == right.named && left.options == right.options && left.words == right.words &&
      (left.row as NSDictionary).isEqual(to: right.row)
  }

  private static var voices: [Color] { [0x8CCBFF, 0xFFB4A2, 0xB9E3B0, 0xE2C4FF].map { Color(hex: $0) } }

  var body: some View {
    let lines = words.lines(mode)
    let speaker = CoreFailure.label(row.s("speaker"))
    let overlap = row.n("overlap") == 1 ? AppLanguage.text(" · Overlap") : ""
    // Plain subtitles often hold a whole sentence or two, and those read better a little smaller.
    let long = lines[0].text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) } > 64
    HStack(spacing: 0) {
      Button(action: play) {
        VStack(alignment: .leading, spacing: 4) {
          if (named && !speaker.isEmpty) || !overlap.isEmpty {
            Text(speaker + overlap).font(.caption.weight(.semibold)).foregroundStyle(Self.voices[Palette.index(speaker, of: Self.voices.count)])
          }
          Text(lines[0].text).font(long ? .title3.weight(.bold) : .title2.weight(.bold)).foregroundStyle(.white)
          if lines.count > 1 { Text(lines[1].text).font(.subheadline).foregroundStyle(.white.opacity(0.74)) }
        }
        .multilineTextAlignment(.leading).lineSpacing(2)
        .opacity(current ? 1 : browsing ? 0.8 : 0.52)
        .scaleEffect(current || still ? 1 : 0.92, anchor: .leading)
        .padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(timeLabel(start))
      .accessibilityIdentifier("subtitles.row.\(row.cueID)")
      .accessibilityAddTraits(current ? .isSelected : [])
      if current || browsing {
        Menu(content: actions) {
          VStack(spacing: 4) {
            Image(systemName: "ellipsis").font(.body.weight(.semibold))
            Text(timeLabel(start)).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).fixedSize()
          }
          .foregroundStyle(.white.opacity(0.74)).frame(width: 52, height: 48).contentShape(Rectangle())
        }
        .accessibilityLabel("Line options").accessibilityValue(timeLabel(start))
        .accessibilityIdentifier("subtitles.rowMenu.\(row.cueID)").transition(.opacity)
      } else {
        Color.clear.frame(width: 52, height: 1)
      }
    }
    .padding(.leading, 20).padding(.trailing, 8)
    .contextMenu(menuItems: actions)
    .animation(still ? nil : .spring(response: 0.48, dampingFraction: 0.86), value: current)
    .animation(.easeOut(duration: 0.2), value: browsing)
    .placedWhole()
  }
}

private extension View {
  /// Lines arriving above move a row at once. Its own animations must not carry it across its neighbours.
  @ViewBuilder func placedWhole() -> some View {
    if #available(iOS 17, *) { geometryGroup() } else { self }
  }
}
