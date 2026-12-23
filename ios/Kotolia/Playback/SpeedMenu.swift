import SwiftUI

enum PlaybackSpeed {
  static let range = 0.1...30.0
  static let presets = [0.5, 0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 7, 8]
  static func hold(_ value: Double) -> Double { range.contains(value) ? value : 3 }
  static func parse(_ text: String) -> Double? {
    let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".")
    guard raw.allSatisfy({ $0.isNumber || $0 == "." }), let rate = Double(raw),
          range.contains(rate) else { return nil }
    return rate
  }
}

struct SpeedMenu<Content: View>: View {
  let rate: Double
  var hold = false
  var editing: (Bool) -> Void = { _ in }
  let select: (Double) -> Void
  @ViewBuilder let label: () -> Content
  @State private var customSpeed = ""
  @State private var entering = false
  private var title: String { hold ? AppLanguage.text("Long-press speed") : AppLanguage.text("Playback speed") }

  var body: some View {
    Steady(rate) { menu }
    .accessibilityLabel(title)
    .accessibilityValue("\(rate.formatted())×")
    .alert(hold ? AppLanguage.text("Custom long-press speed") : AppLanguage.text("Custom playback speed"), isPresented: $entering) {
      TextField("e.g. 12.5", text: $customSpeed).keyboardType(.decimalPad)
      Button("Save") { if let value = PlaybackSpeed.parse(customSpeed) { select(value) } }
        .disabled(PlaybackSpeed.parse(customSpeed) == nil)
      Button("Cancel", role: .cancel) {}
    } message: { Text("Enter a speed from 0.1 to 30. Decimals are allowed. High speeds may mute audio or skip frames.") }
    .onChange(of: entering) { if !$0 { editing(false) } }
  }

  private var menu: some View {
    Menu {
      Button("Custom…") {
        customSpeed = ""
        editing(true)
        entering = true
      }
      Divider()
      ForEach(PlaybackSpeed.presets.filter { !hold || $0 >= 1.5 }, id: \.self) { value in
        Button { select(value) } label: {
          if value == rate { Label("\(value.formatted())×", systemImage: "checkmark") }
          else { Text("\(value.formatted())×") }
        }
      }
    } label: { label() }
  }
}
