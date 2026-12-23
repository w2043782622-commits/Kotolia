import SwiftUI

/// Position is the fraction of the space left after fitting the box. A bottom
/// anchor therefore stays at the bottom after rotation and on a smaller pane.
struct SubtitlePlacement: Codable, Equatable {
  var x = 0.5
  var y = 0.98
  var width = 0.94
  var height = 0.38

  func frame(in size: CGSize) -> CGRect {
    let w = max(0, size.width), h = max(0, size.height)
    let boxWidth = min(w, max(120, w * width))
    let boxHeight = min(h, max(56, h * height))
    return CGRect(x: max(0, min(1, x)) * (w - boxWidth), y: max(0, min(1, y)) * (h - boxHeight),
                  width: boxWidth, height: boxHeight)
  }

  func moved(by delta: CGSize, in size: CGSize) -> Self {
    guard delta != .zero else { return self }
    let box = frame(in: size)
    var next = self
    if size.width > box.width {
      next.x = max(0, min(1, (box.minX + delta.width) / (size.width - box.width)))
    }
    if size.height > box.height {
      next.y = max(0, min(1, (box.minY + delta.height) / (size.height - box.height)))
    }
    return next
  }

  func resized(by delta: CGSize, in size: CGSize) -> Self {
    let box = frame(in: size)
    guard size.width > 0, size.height > 0, delta != .zero else { return self }
    var next = self
    next.width = min(1, max(120, box.width + delta.width) / size.width)
    next.height = min(1, max(56, box.height - delta.height) / size.height)
    // The handle is at the upper right. Keep the opposite corner fixed
    // until the resized frame meets an edge of the video.
    let resized = next.frame(in: size)
    if size.width > resized.width {
      next.x = min(1, max(0, box.minX / (size.width - resized.width)))
    }
    if size.height > resized.height {
      next.y = min(1, max(0, (box.maxY - resized.height) / (size.height - resized.height)))
    }
    return next
  }
}

/// Preserve a manual frame when text fits. On narrow panes, let the default
/// frame grow for wrapped or overlapping bilingual lines before shrinking text.
struct SubtitleTextLayout {
  let frame: CGRect
  let fontSize: CGFloat
  let measuredHeight: CGFloat

  init(text: String, fontSize: CGFloat, placement: SubtitlePlacement, area: CGSize, adjusting: Bool) {
    self.init([CaptionLine(text: text)], fontSize: fontSize, placement: placement, area: area, adjusting: adjusting)
  }

  init(_ lines: [CaptionLine], fontSize: CGFloat, placement: SubtitlePlacement, area: CGSize, adjusting: Bool) {
    let base = placement.frame(in: area)
    let inset: CGFloat = 11
    let textWidth = max(1, base.width - 24)
    func height(for size: CGFloat) -> CGFloat {
      lines.reduce(inset) { height, line in
        let font = UIFont.systemFont(ofSize: CaptionLine.size(size, original: line.original), weight: line.original ? .regular : .semibold)
        let bounds = (line.text as NSString).boundingRect(
          with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
          options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
        return height + ceil(bounds.height)
      }
    }

    let desired = height(for: fontSize)
    var box = base
    var size = fontSize
    if desired > box.height && !adjusting {
      let minimum = min(fontSize, 12)
      let readable = height(for: minimum)
      let preferred = placement == SubtitlePlacement() ? min(desired, area.height * 0.7) : 0
      box.size.height = min(area.height, max(base.height, readable, preferred))
      box.origin.y = min(1, max(0, placement.y)) * (area.height - box.height)
      if desired > box.height {
        var upper = fontSize
        size = minimum
        for _ in 0..<5 {
          let mid = (upper + size) / 2
          if height(for: mid) <= box.height { size = mid } else { upper = mid }
        }
      }
    }
    self.frame = box
    self.fontSize = size
    measuredHeight = size == fontSize ? desired : height(for: size)
  }
}

struct SubtitleBox: View {
  let captions: [CaptionLine]
  let fontSize: Double
  let showControls: Bool
  @Binding var adjusting: Bool
  @AppStorage("subtitlePlacement") private var storage = Data()
  @GestureState private var move = CGSize.zero
  @GestureState private var resize = CGSize.zero

  private var placement: SubtitlePlacement {
    (try? JSONDecoder().decode(SubtitlePlacement.self, from: storage)) ?? SubtitlePlacement()
  }

  private func save(_ value: SubtitlePlacement) {
    if let data = try? JSONEncoder().encode(value) { storage = data }
  }

  var body: some View {
    GeometryReader { geometry in
      let inline = geometry.size.height < 280
      let top: CGFloat = adjusting ? 56 : showControls ? (inline ? 56 : geometry.size.height / 2 + 12) : 8
      let bottom: CGFloat = !adjusting && showControls ? 50 : 8
      let area = CGSize(width: max(0, geometry.size.width - 16), height: max(0, geometry.size.height - top - bottom))
      let base = placement
      let placement = base.moved(by: move, in: area).resized(by: resize, in: area)
      let lines = captions.isEmpty && adjusting ? [CaptionLine(text: AppLanguage.text("Subtitle preview"))] : captions
      let content = SubtitleTextLayout(lines, fontSize: fontSize, placement: placement, area: area, adjusting: adjusting)
      let box = content.frame
      if adjusting {
        Color.black.opacity(0.22).contentShape(Rectangle())
        toolbar(area, base: base)
        RoundedRectangle(cornerRadius: 14)
          .fill(.black.opacity(0.18))
          .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white, lineWidth: 2))
          .overlay(alignment: .topLeading) {
            if box.width >= 220 || box.height >= 104 {
              Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .frame(width: 44, height: 44)
            }
          }
          .contentShape(Rectangle())
          .gesture(DragGesture(coordinateSpace: .global)
            .updating($move) { gesture, offset, _ in offset = gesture.translation }
            .onEnded { save(base.moved(by: $0.translation, in: area)) })
          .accessibilityElement()
          .accessibilityLabel("Move subtitles")
          .accessibilityIdentifier("player.box")
          .accessibilityAdjustableAction { direction in
            save(base.moved(by: CGSize(width: 0, height: direction == .increment ? -16 : 16), in: area))
          }
          .overlay(alignment: .topTrailing) {
            Image(systemName: "arrow.up.right.and.arrow.down.left")
              .font(.body.bold()).foregroundStyle(.black)
              .frame(width: 34, height: 34).background(.white, in: Circle())
              .frame(width: 44, height: 44).contentShape(Rectangle())
              .gesture(DragGesture(coordinateSpace: .global)
                .updating($resize) { gesture, offset, _ in offset = gesture.translation }
                .onEnded { save(base.resized(by: $0.translation, in: area)) })
              .accessibilityLabel("Resize subtitles").accessibilityIdentifier("player.resizeBox")
              .accessibilityAdjustableAction { direction in
                let delta: CGFloat = direction == .increment ? 16 : -16
                save(base.resized(by: CGSize(width: delta, height: -delta), in: area))
              }
          }
          .frame(width: box.width, height: box.height)
          .position(x: box.midX + 8, y: box.midY + top)
      }
      CaptionText(lines: lines, size: content.fontSize).minimumScaleFactor(0.8)
        .allowsTightening(true).shadow(color: .black.opacity(0.7), radius: 3, y: 1)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.bottom, 5)
        .padding(.trailing, adjusting && box.height < 104 ? 42 : 5)
        .padding(.leading, adjusting && box.height < 104 && box.width >= 220 ? 42 : 5)
        .frame(width: box.width, height: box.height, alignment: .bottom)
        .clipped().position(x: box.midX + 8, y: box.midY + top)
        .allowsHitTesting(false)
    }
    .allowsHitTesting(adjusting)
    .accessibilityAction(.escape) { adjusting = false }
  }

  private func toolbar(_ area: CGSize, base: SubtitlePlacement) -> some View {
    HStack(spacing: 6) {
      Button { save(SubtitlePlacement()) } label: {
        Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
      }.accessibilityLabel("Reset").accessibilityIdentifier("player.resetBox")
      Menu {
        Section("Move subtitles") {
          Button("Up") { save(base.moved(by: CGSize(width: 0, height: -16), in: area)) }
          Button("Down") { save(base.moved(by: CGSize(width: 0, height: 16), in: area)) }
          Button("Left") { save(base.moved(by: CGSize(width: -16, height: 0), in: area)) }
          Button("Right") { save(base.moved(by: CGSize(width: 16, height: 0), in: area)) }
        }
        Section("Resize subtitles") {
          Button("Wider") { save(base.resized(by: CGSize(width: 16, height: 0), in: area)) }
          Button("Narrower") { save(base.resized(by: CGSize(width: -16, height: 0), in: area)) }
          Button("Taller") { save(base.resized(by: CGSize(width: 0, height: -16), in: area)) }
          Button("Shorter") { save(base.resized(by: CGSize(width: 0, height: 16), in: area)) }
        }
      } label: {
        Image(systemName: "move.3d").frame(width: 44, height: 44)
      }.accessibilityLabel("Adjust subtitle box")
      Spacer(minLength: 0)
      Button { adjusting = false } label: {
        Label("Lock subtitles", systemImage: "lock.fill").lineLimit(1).minimumScaleFactor(0.7)
          .frame(minHeight: 44).padding(.horizontal, 12)
      }
      .accessibilityIdentifier("player.lockBox").keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 6).background(.black.opacity(0.78), in: Capsule()).padding(6)
  }
}
