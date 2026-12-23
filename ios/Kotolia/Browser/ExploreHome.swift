import SwiftUI

/// The mascot rises from behind the search field, then rests her hands on its edge. She hops when tapped.
struct MascotField<Field: View>: View {
  let height: CGFloat
  @ViewBuilder let field: () -> Field
  @Environment(\.accessibilityReduceMotion) private var still
  @State private var rise: CGFloat = 1
  @State private var grip: CGFloat = 0

  var body: some View {
    if height < 60 { field() } else {
      // Both layers share one canvas, 360 wide, with the edge of the field at 298 and the hands from 280 to 330.
      let unit = height / 298
      ZStack(alignment: .top) {
        Image(.mascotPeek).resizable().frame(width: unit * 360, height: height)
          .offset(y: rise * height).frame(width: unit * 360, height: height).clipped().contentShape(Rectangle())
          .onTapGesture(perform: hop)
          .accessibilityLabel(Text(verbatim: "Kotolia")).accessibilityAddTraits(.isHeader)
        field().padding(.top, height)
        Image(.mascotHands).resizable().frame(width: unit * 360, height: unit * 50)
          .offset(y: unit * 280 - (1 - grip) * 9).opacity(min(1, grip * 3))
          .allowsHitTesting(false).accessibilityHidden(true)
      }.onAppear(perform: arrive)
    }
  }

  private func arrive() {
    guard rise == 1 else { return }
    if still { rise = 0; grip = 1; return }
    withAnimation(.spring(response: 0.46, dampingFraction: 0.64)) { rise = 0 }
    withAnimation(.spring(response: 0.32, dampingFraction: 0.52).delay(0.24)) { grip = 1 }
  }

  private func hop() {
    guard !still else { return }
    withAnimation(.easeOut(duration: 0.12)) { rise = 0.14 }
    withAnimation(.spring(response: 0.36, dampingFraction: 0.42).delay(0.12)) { rise = 0 }
  }
}

/// A pale moon behind her, as in the films' own skies.
struct Moon: View {
  let radius: CGFloat
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let light = Color(hex: scheme == .dark ? 0x1E4672 : 0xC4E3FF)
    ZStack {
      Circle().fill(RadialGradient(colors: [light.opacity(0.55), light.opacity(0)], center: .center, startRadius: 0, endRadius: radius * 1.9))
        .frame(width: radius * 3.8, height: radius * 3.8)
      Circle().fill(LinearGradient(colors: [light, light.opacity(0.12)], startPoint: .top, endPoint: .bottom))
        .frame(width: radius * 2, height: radius * 2)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// A site's own icon, or its initial on a colour that always belongs to that site.
struct SiteTile: View {
  let url: URL
  let name: String
  let size: CGFloat
  @State private var image: UIImage?

  var body: some View {
    let host = (url.host ?? "").replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
    Group {
      if let image {
        shape.fill(.white).overlay { Image(uiImage: image).resizable().scaledToFit().frame(width: size * 0.56, height: size * 0.56) }
      } else {
        shape.fill(LinearGradient(colors: Palette.ink(site: host), startPoint: .topLeading, endPoint: .bottomTrailing))
          .overlay {
            Text(verbatim: String((name.isEmpty ? host : name).prefix(1)).uppercased())
              .font(.system(size: size * 0.46, weight: .black)).foregroundStyle(.white)
          }
      }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
    .task(id: url) {
      image = nil
      if !url.isVideo, let data = await SiteIcons.read(url), !Task.isCancelled { image = UIImage(data: data) }
    }
  }
}

extension LibraryStore {
  /// Bookmarks and visited pages stay on the device and are matched there.
  func suggestions(_ query: String, limit: Int = 8) -> [Record] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    var seen = Set<String>()
    return Array((state.list("bookmarks") + state.list("history")).filter { row in
      (term.isEmpty || row.s("title").localizedCaseInsensitiveContains(term) || row.s("url").localizedCaseInsensitiveContains(term))
        && seen.insert(row.s("url")).inserted
    }.prefix(limit))
  }
}

struct SuggestionRow: View {
  let row: Record
  let open: (URL) -> Void
  var body: some View {
    if let url = URL(string: row.s("url")) {
      let host = url.host ?? ""
      let title = row.s("title").isEmpty ? host : row.s("title")
      Button { open(url) } label: {
        HStack(spacing: 14) {
          SiteTile(url: url, name: title, size: 38)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).lineLimit(1)
            if host != title { Text(verbatim: host).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
          }
          Spacer(minLength: 0)
        }.padding(.vertical, 8).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }
}

/// Everything kept in the browser, behind one button.
struct ExploreMenu: View {
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("exploreTabs") private var exploreTabs = true
  let showsTabs: Bool
  let tabs: () -> Void
  let open: (ExploreRoute) -> Void

  var body: some View {
    Menu {
      if showsTabs && exploreTabs && !store.webTabs.isEmpty {
        Button(action: tabs) {
          Label("Tabs", systemImage: "square.on.square")
          Text(verbatim: String(store.webTabs.count))
        }.accessibilityIdentifier("explore.tabs")
      }
      Button { open(.bookmarks) } label: { Label("Bookmarks", systemImage: "bookmark") }
      Button { open(.playback) } label: { Label("Playback history", systemImage: "play.circle") }
      Button { open(.history) } label: { Label("Recent pages", systemImage: "clock.arrow.circlepath") }
    } label: {
      Label("More", systemImage: "line.3.horizontal").labelStyle(.iconOnly).font(.title3.weight(.semibold))
        .foregroundStyle(Palette.ink).frame(width: 48, height: 48).contentShape(Rectangle())
    }.menuOrder(.fixed).accessibilityIdentifier("explore.menu")
  }
}
