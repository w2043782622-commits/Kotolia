import SwiftUI

/// What a line says. `lead` is read first, and `original` is empty when there is only one language.
struct CueText: Equatable {
  let lead: String
  let original: String

  /// The languages to read, in order. The second one is set smaller.
  func lines(_ mode: String) -> [CaptionLine] {
    switch mode {
    case "original": return [CaptionLine(text: original.isEmpty ? lead : original)]
    case "translation": return [CaptionLine(text: lead)]
    default: return [CaptionLine(text: lead)] + (original.isEmpty ? [] : [CaptionLine(text: original, original: true)])
    }
  }

  /// Lines in one kind of script followed by lines in another, such as Chinese above English.
  static func twoLanguages(_ text: String) -> CueText? {
    let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let scripts = lines.compactMap(isEastAsian)
    guard lines.count > 1, scripts.count == lines.count, let turn = scripts.firstIndex(where: { $0 != scripts[0] }),
          scripts[turn...].allSatisfy({ $0 == scripts[turn] }) else { return nil }
    return CueText(lead: lines[..<turn].joined(separator: "\n"), original: lines[turn...].joined(separator: "\n"))
  }

  /// One odd line does not make a file bilingual, so at least half of them have to agree.
  static func carriesTwoLanguages(_ rows: [Record]) -> Bool {
    guard !rows.isEmpty, rows.allSatisfy({ $0.s("translation").isEmpty }) else { return false }
    return rows.filter { twoLanguages($0.s("text")) != nil }.count * 2 >= rows.count
  }

  /// Nil when a line has no letters to judge by. Names in Latin letters are common in Chinese and Japanese text.
  private static func isEastAsian(_ line: String) -> Bool? {
    var eastern = 0, other = 0
    for scalar in line.unicodeScalars where scalar.properties.isAlphabetic {
      switch scalar.value {
      case 0x1100...0x11FF, 0x2E80...0x2FDF, 0x3005...0x3007, 0x3021...0x318F, 0x31F0...0x31FF, 0x3400...0x4DBF,
           0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x323AF: eastern += 1
      default: other += 1
      }
    }
    return eastern + other == 0 ? nil : eastern * 4 >= other
  }
}

extension Dictionary where Key == String, Value == Any {
  /// A translation leads its source. Files that already carry two languages in one line, as fan subtitles do,
  /// are read the same way when `dual` is set. Everything else is a single language.
  func cueText(dual: Bool) -> CueText {
    let source = s("text").trimmingCharacters(in: .whitespacesAndNewlines)
    let translation = s("translation").trimmingCharacters(in: .whitespacesAndNewlines)
    if !translation.isEmpty { return CueText(lead: translation, original: translation == source ? "" : source) }
    return (dual ? CueText.twoLanguages(source) : nil) ?? CueText(lead: source, original: "")
  }
}

/// A line over the picture. The language being read leads and its original is smaller below it.
struct CaptionLine: Equatable {
  let text: String
  var original = false

  static func size(_ size: CGFloat, original: Bool) -> CGFloat { original ? max(min(size, 12), size * 0.8) : size }
}

struct CaptionText: View {
  let lines: [CaptionLine]
  let size: CGFloat

  var body: some View {
    lines.indices.reduce(Text(verbatim: "")) { text, index in
      let line = lines[index]
      return text + Text(verbatim: (index == 0 ? "" : "\n") + line.text)
        .font(.system(size: CaptionLine.size(size, original: line.original), weight: line.original ? .regular : .semibold))
        .foregroundColor(.white.opacity(line.original ? 0.84 : 1))
    }.multilineTextAlignment(.center)
  }
}
