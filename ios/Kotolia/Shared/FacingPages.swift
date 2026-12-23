import SwiftUI

/// Where a page parts into two: the picture before the seam, everything else after it.
struct Spread: Equatable {
  let seam: CGFloat
  /// What a bent fold takes on either side of the seam.
  let margin: CGFloat
}

extension GeometryProxy {
  /// A fold that is bent right now.
  var activeDivision: CGRect? {
    if #available(iOS 27.1, *) { return reservedRegions(kind: .division).first?.frame }
    return nil
  }

  /// A camera looks out of the screen right now.
  var isOccluded: Bool {
    if #available(iOS 27.1, *) { return !reservedRegions(kind: .occlusion).isEmpty }
    return false
  }

  /// A bent fold lying across the page, like the hinge of a laptop.
  var crease: CGRect? { activeDivision.flatMap { $0.width > $0.height ? $0 : nil } }

  /// An open page has one seam, flat or bent, so bending it only moves the margins.
  func spread(_ width: UserInterfaceSizeClass?) -> Spread? {
    if #available(iOS 27.1, *),
       let fold = reservedRegions(kind: .division, options: .includeInactive).first, fold.frame.height > fold.frame.width {
      return Spread(seam: fold.frame.midX, margin: fold.isActive ? fold.frame.width / 2 : 0)
    }
    // Wide and low, a picture across the top would leave no room for what follows it.
    let whole = size.height + safeAreaInsets.top + safeAreaInsets.bottom
    guard width == .regular, size.width > size.height, whole < 700 else { return nil }
    return Spread(seam: (size.width + safeAreaInsets.leading + safeAreaInsets.trailing) / 2 - safeAreaInsets.leading, margin: 0)
  }
}

extension EnvironmentValues {
  /// Bars stand beside the page instead of above and below it.
  var barsBeside: Bool {
    if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
    return false
  }
}

/// An open book. The picture fills one page, what belongs to it scrolls on the other.
struct FacingPages<Picture: View, Page: View>: View {
  let spread: Spread
  let height: CGFloat
  let edges: EdgeInsets
  let tone: Ambient
  /// The size of the picture, and how far its words keep from each side.
  @ViewBuilder let picture: (CGSize, EdgeInsets) -> Picture
  @ViewBuilder let page: () -> Page

  var body: some View {
    let size = CGSize(width: edges.leading + spread.seam + RisingPage.corner, height: height + edges.top + edges.bottom)
    ZStack(alignment: .topLeading) {
      picture(size, EdgeInsets(top: edges.top, leading: edges.leading, bottom: edges.bottom + 24, trailing: RisingPage.corner + spread.margin))
        .padding(.top, -edges.top).padding(.leading, -edges.leading).padding(.bottom, -edges.bottom).modifier(PlainTopEdge())
      page().padding(.leading, spread.margin).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          AmbientPage(tone: tone)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: RisingPage.corner, bottomLeadingRadius: RisingPage.corner, style: .continuous))
            .ignoresSafeArea()
        }
        .padding(.leading, spread.seam)
    }
  }
}

/// The page that follows a picture rises over its foot.
struct RisingPage: ViewModifier {
  static let corner: CGFloat = 22
  let tone: Ambient
  let shown: Bool

  func body(content: Content) -> some View {
    content.overlay(alignment: .bottom) {
      if shown {
        AmbientPage(tone: tone).frame(height: Self.corner)
          .clipShape(UnevenRoundedRectangle(topLeadingRadius: Self.corner, topTrailingRadius: Self.corner, style: .continuous))
          .allowsHitTesting(false)
      }
    }
  }
}

/// No bar is drawn over a picture: it reaches the top of the screen untouched.
struct PlainTopEdge: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 26, *) { content.scrollEdgeEffectHidden(for: .top) } else { content }
  }
}

/// Buttons in a row fade out before the clock and the buttons beside the page instead of sliding beneath them.
struct ClearOfBars: ViewModifier {
  @Environment(\.barsBeside) private var barsBeside

  func body(content: Content) -> some View {
    content.mask {
      HStack(spacing: 0) {
        // Before the page there is nothing to keep clear of.
        Color.black.padding(.leading, -80)
        LinearGradient(colors: [.black, .black.opacity(barsBeside ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 20)
        if !barsBeside { Color.black.frame(width: 80).padding(.trailing, -80) }
      }.padding(.vertical, -20)
    }
  }
}
