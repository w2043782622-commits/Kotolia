import SwiftUI

/// Colours shared with the Android client. Blue is for actions, coral only for watch progress.
enum Palette {
  static let background = dynamic(0xF3F6FB, 0x080E18)
  static let surface = dynamic(0xFFFFFF, 0x131C2A)
  static let field = dynamic(0xFFFFFF, 0x202D40)
  static let ink = dynamic(0x0B1F38, 0xE8EFF9)
  static let chip = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(Color(hex: 0xE8EFF9)).withAlphaComponent(0.1) : UIColor.white.withAlphaComponent(0.82) })
  static let accent = dynamic(0x0F5CB0, 0x8CCBFF)
  static let coral = Color(hex: 0xFF7F68)
  static let night = Color(hex: 0x06182E)

  private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
  }

  private static let inks: [(UInt32, UInt32)] = [
    (0x0F5CB0, 0x083870), (0x1C7C8C, 0x0B3E52), (0xC4553F, 0x6B1D28), (0x5B55B5, 0x2A2560),
    (0x2F7D5B, 0x123F34), (0xB07A2A, 0x5C3514), (0x9A4A7F, 0x4A1F47), (0x4B6C8F, 0x1D3049),
  ]

  private static let siteInks: [UInt32] = [
    0x2468C9, 0xC9402C, 0x12806A, 0x7A4FC4, 0xB0620C, 0x0B7FA6, 0xB23A78, 0x4C5F86,
  ]

  /// The Android client picks colours with the same hash, so a name looks the same on both.
  private static func hash(_ name: String) -> Int { Int(name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }) }

  /// A stable place in a short list of colours.
  static func index(_ name: String, of count: Int) -> Int { (hash(name) & 0xffff) % count }

  /// The same title always gets the same printed cover.
  static func inks(for title: String) -> [Color] {
    let pair = inks[(hash(title) & 0xffff) % inks.count]
    return [Color(hex: pair.0), Color(hex: pair.1)]
  }

  static func ink(site host: String) -> [Color] {
    let index = hash(host) % siteInks.count
    let value = siteInks[index < 0 ? index + siteInks.count : index]
    let light = [value >> 16 & 255, value >> 8 & 255, value & 255].reduce(UInt32(0)) { $0 << 8 | ($1 + (255 - $1) * 22 / 100) }
    return [Color(hex: light), Color(hex: value)]
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
  }
}

/// The light a film throws into the room. Pages tint themselves with the glow and scrims use the shade.
struct Ambient: Equatable {
  var glow = Color(hex: 0x68B8F8)
  var shade = Palette.night

  private init(glow: Color, shade: Color) { self.glow = glow; self.shade = shade }
  init() {}

  /// Saturated pixels outweigh mattes and paper white. The shade stays dark enough for white text.
  init?(_ image: UIImage) {
    guard let source = image.cgImage else { return nil }
    let side = 16
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
      guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
        bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      context.interpolationQuality = .medium
      context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drawn else { return nil }
    var sum = SIMD3<Double>.zero
    var total = 0.0
    for index in stride(from: 0, to: pixels.count, by: 4) {
      let rgb = SIMD3(Double(pixels[index]), Double(pixels[index + 1]), Double(pixels[index + 2])) / 255
      let weight = 0.02 + (rgb.max() - rgb.min()) * rgb.max()
      sum += rgb * weight
      total += weight
    }
    let average = sum / total
    let glow = average / Swift.max(average.max(), 0.05) * 0.92
    var shade = glow * 0.38
    func luminance(_ value: SIMD3<Double>) -> Double {
      func linear(_ channel: Double) -> Double { channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4) }
      return 0.2126 * linear(value.x) + 0.7152 * linear(value.y) + 0.0722 * linear(value.z)
    }
    while luminance(shade) > 0.03 { shade *= 0.8 }
    self.init(glow: Color(red: glow.x, green: glow.y, blue: glow.z), shade: Color(red: shade.x, green: shade.y, blue: shade.z))
  }
}

/// The page keeps its own colour and takes on a little of the film in front of it.
struct AmbientPage: View {
  let tone: Ambient
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    Palette.background.overlay(tone.glow.opacity(scheme == .dark ? 0.10 : 0.09))
  }
}

private struct PressedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
  /// Whether the button around a view is being touched.
  var pressed: Bool {
    get { self[PressedKey.self] }
    set { self[PressedKey.self] = newValue }
  }
}

/// Covers and tiles give slightly under the finger.
struct PressStyle: ButtonStyle {
  var scale: CGFloat = 0.96
  @Environment(\.accessibilityReduceMotion) private var still
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.environment(\.pressed, configuration.isPressed).scaleEffect(configuration.isPressed && !still ? scale : 1)
      .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
  }
}

/// Coral always means the same thing: how far into the film you are.
struct WatchedBar: View {
  let amount: Double
  var height: CGFloat = 4
  var body: some View {
    Capsule().fill(.white.opacity(0.42)).frame(height: height)
      .overlay {
        GeometryReader { bar in Capsule().fill(Palette.coral).frame(width: bar.size.width * min(1, max(0, amount))) }
      }.accessibilityHidden(true)
  }
}

/// A film without artwork gets a printed cover.
struct TitleCover: View {
  let title: String
  var folder = false
  var body: some View {
    GeometryReader { cover in
      let size = max(cover.size.width, cover.size.height) * 0.78
      let glyph = title.first { $0.isLetter || $0.isNumber }
      LinearGradient(colors: Palette.inks(for: title), startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(alignment: folder || glyph == nil ? .center : .bottomTrailing) {
          if folder || glyph == nil {
            Image(systemName: folder ? "folder.fill" : "play.fill").font(.title).foregroundStyle(.white.opacity(0.9))
          } else if let glyph {
            Text(String(glyph).uppercased()).font(.system(size: size, weight: .black)).foregroundStyle(.white.opacity(0.2))
              .fixedSize().offset(x: size * 0.08, y: size * 0.22)
          }
        }
    }.clipped().accessibilityHidden(true)
  }
}
