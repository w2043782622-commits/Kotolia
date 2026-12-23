import SwiftUI

struct ScopeChoice: Identifiable {
  let id: String
  let title: String
  var icon: String?
}

/// The film in front, then everything else: this device, servers, favorites and folders on one shelf.
struct LibraryHome<Welcome: View, FolderMenu: View>: View {
  let contents: LibraryContents
  let grid: LibraryContents
  /// What the source on screen puts in front.
  let staged: LibraryContents
  let folder: String
  /// The chip just picked, a moment before its page follows.
  let chosen: String
  let choices: [ScopeChoice]
  let actions: LibraryActions
  @Binding var pinned: Bool
  /// The film in front has a page of its own beside the shelf.
  @Binding var facing: Bool
  @ViewBuilder let folderMenu: () -> FolderMenu
  @ViewBuilder let welcome: () -> Welcome
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.horizontalSizeClass) private var widthClass
  @AppStorage("librarySort") private var sort = LibrarySort.added
  @State private var selection: String?
  @State private var tone = Ambient()

  private var featured: Record? {
    let front = staged.featured
    return front.first { $0.collectionID == selection } ?? front.first
  }

  /// With nothing to choose between yet, the welcome already offers every way to begin.
  private var showsScopes: Bool {
    !contents.isEmpty || folder != "all" || choices.contains { !["all", LibraryScope.device, "favorites", ""].contains($0.id) }
  }

  var body: some View {
    GeometryReader { proxy in
      let top = proxy.safeAreaInsets.top
      let whole: CGFloat = proxy.size.height + top + proxy.safeAreaInsets.bottom
      let wide: CGFloat = proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
      let limit: CGFloat = max(320, min(wide * 1.44, 760))
      // On its side a phone shows the picture and the whole row of sources, clear of the tab bar.
      let low = whole < 480 && !typeSize.isAccessibilitySize
      let tall = low ? min(max(whole - proxy.safeAreaInsets.bottom - 54, 240), 320) : min(max(whole * 0.66, 320), limit)
      let crease = proxy.crease
      let bend = (crease?.height ?? 0) / 2
      if featured != nil, let spread = proxy.spread(widthClass) {
        FacingPages(spread: spread, height: proxy.size.height, edges: proxy.safeAreaInsets, tone: tone) { stage($0, $1, true) } page: {
          titles(proxy, side: true) { EmptyView() }
        }.onAppear { facing = true }.onDisappear { facing = false }
      } else {
        titles(proxy, bend: bend) {
          if featured != nil {
            let size = CGSize(width: wide, height: crease.map { top + $0.midY + RisingPage.corner } ?? tall)
            stage(size, EdgeInsets(top: 0, leading: proxy.safeAreaInsets.leading, bottom: bend, trailing: proxy.safeAreaInsets.trailing), false)
              .padding(.top, -top).padding(.leading, -proxy.safeAreaInsets.leading).padding(.trailing, -proxy.safeAreaInsets.trailing)
          } else { welcome() }
        }
      }
    }
    // A keyboard belongs to the sheet above. The page behind it stays where it is.
    .ignoresSafeArea(.keyboard)
    .background(AmbientPage(tone: tone).ignoresSafeArea())
    .task(id: (featured.map { staged.cover(for: $0).identifier + staged.cover(for: $0).s("poster") } ?? "") + String(store.coverRevision)) {
      let next: Ambient?
      if let featured { next = await VideoCover.tone(staged.cover(for: featured), revision: store.coverRevision) }
      else { next = nil }
      if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.45)) { tone = next ?? Ambient() } }
    }
  }

  private func stage(_ size: CGSize, _ edges: EdgeInsets, _ facing: Bool) -> some View {
    Stage(contents: staged, selection: $selection, tone: tone, size: size, edges: edges, facing: facing, actions: actions).id(folder)
      // Coming back from a film puts that film in front, whatever was looked at before.
      .onChange(of: staged.featured.first?.collectionID) { _ in withAnimation(.smooth(duration: 0.35)) { selection = nil } }
  }

  /// The sources and all they hold, below whatever leads the page.
  private func titles<Lead: View>(_ proxy: GeometryProxy, side: Bool = false, bend: CGFloat = 0, @ViewBuilder lead: () -> Lead) -> some View {
    let top = proxy.safeAreaInsets.top
    let lead = lead()
    return ScrollViewReader { reader in
      ScrollView {
        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
          lead
          // The chips stop reporting once they are pinned, so the line above them tells when they arrive.
          Color.clear.frame(height: 1 + bend).id("shelf")
            .onGeometryChange(for: Bool.self) {
              $0.frame(in: .global).minY <= proxy.frame(in: .global).minY + 4
            } action: { reached in
              withAnimation(.easeOut(duration: 0.18)) { pinned = reached }
            }
          Section {
            shelf.padding(.top, 6)
              .frame(maxWidth: .infinity, minHeight: folder == "all" ? 0 : proxy.size.height - 64, alignment: .top)
          } header: {
            if showsScopes { ScopeChips(choices: choices, current: chosen, choose: actions.choose, connect: actions.connect)
              .background {
                AmbientPage(tone: tone)
                  .clipShape(UnevenRoundedRectangle(topLeadingRadius: side ? RisingPage.corner : 0, style: .continuous))
                  .padding(.top, side ? -top : -top - 1).padding(.leading, side ? 0 : -80).padding(.trailing, -80)
                  .opacity(pinned ? 1 : 0)
              }
            }
          }
        }.padding(.bottom, 24)
      }
      // Scrolled past the stage, the new source begins right under the chips.
      .onChange(of: folder) { _ in if featured != nil, pinned || side { reader.scrollTo("shelf", anchor: .top) } }
    }
    .modifier(PlainTopEdge())
  }

  @ViewBuilder private var shelf: some View {
    if let shelf = remote.shelf(scope: folder) {
      if !shelf.libraries.isEmpty {
        ServerHome(shelf: shelf, index: { actions.index(shelf.id) }) { actions.inspect(shelf.server, $0) }.id(folder)
      } else if shelf.server.isCatalog && shelf.loading {
        ProgressView().padding(.vertical, 60).frame(maxWidth: .infinity)
      } else { ShareHome(level: remote.folders(shelf.server).root) { actions.inspect(shelf.server, $0) }.id(folder) }
    } else {
      LazyVStack(alignment: .leading, spacing: 0) {
        if folder == "all" {
          ForEach(remote.shelves) { shelf in
            RemoteRail(shelf: shelf, all: { actions.choose(shelf.server.scope) }) { actions.inspect(shelf.server, $0) }
          }
        }
        if !contents.isEmpty { heading }
        if !grid.isEmpty { films }
        else if folder != "all" { EmptyScope(folder: folder) { actions.choose("all") } }
      }
    }
  }

  private var heading: some View {
    HStack(spacing: 8) {
      Text(folder == "all" ? AppLanguage.text("Video library") : choices.first { $0.id == folder }?.title ?? AppLanguage.text("Video library"))
        .font(.title2.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      folderMenu()
      Menu {
        Picker("Sort by", selection: $sort) {
          ForEach(LibrarySort.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }
      } label: {
        HStack(spacing: 5) {
          if !typeSize.isAccessibilitySize { Text(LocalizedStringKey(sort.rawValue)) }
          Image(systemName: "arrow.up.arrow.down")
        }.font(.subheadline.weight(.medium)).frame(minWidth: 44, minHeight: 44)
      }
      .accessibilityLabel("Sort by").accessibilityValue(Text(LocalizedStringKey(sort.rawValue)))
      .accessibilityIdentifier("library.sort")
    }.padding(.horizontal, 20)
  }

  private var films: some View {
    VStack(spacing: 18) {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 150), spacing: 12, alignment: .top)],
                spacing: 18) {
        ForEach(grid.orderedVideos(sort), id: \.collectionID) { video in
          ShelfCard(item: video, cover: grid.cover(for: video), count: grid.episodes[video.collectionID]?.count ?? 1, actions: actions)
        }
        ForEach(grid.emptySeries, id: \.identifier) { show in
          EmptySeriesCard(show: show) { actions.episodes(show.identifier) }
        }
      }
      if !grid.videos.isEmpty {
        Text("Touch and hold a cover to rename, move or remove it").font(.footnote).foregroundStyle(.secondary)
          .multilineTextAlignment(.center).frame(maxWidth: .infinity)
      }
    }.padding(.horizontal, 20).padding(.top, 4)
  }
}

private struct ScopeChips: View {
  let choices: [ScopeChoice]
  let current: String
  let choose: (String) -> Void
  let connect: () -> Void
  @Environment(\.accessibilityReduceMotion) private var still

  var body: some View {
    // Until a server is connected, the row offers one before the user's own collections.
    let sources = choices.prefix { $0.id != "favorites" }
    ScrollViewReader { reader in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(sources) { chip($0) }
          if sources.count == 1 {
            Button(action: connect) { label(Text("Connect NAS"), "plus", false) }.buttonStyle(PressStyle(scale: 0.94))
              .accessibilityIdentifier("library.connect")
          }
          ForEach(choices.dropFirst(sources.count)) { chip($0) }
        }.padding(.horizontal, 20)
      }
      .onAppear { reader.scrollTo(current) }
      .onChange(of: choices.count) { _ in reader.scrollTo(current) }
      .onChange(of: current) { value in
        withAnimation(still ? nil : .easeOut(duration: 0.25)) { reader.scrollTo(value) }
      }
    }.frame(height: 58).modifier(ClearOfBars())
  }

  private func chip(_ choice: ScopeChoice) -> some View {
    let active = choice.id == current
    return Button { choose(choice.id) } label: { label(Text(verbatim: choice.title), choice.icon, active) }
      .buttonStyle(PressStyle(scale: 0.94)).accessibilityAddTraits(active ? .isSelected : [])
      .accessibilityIdentifier("library.filter." + (choice.id.isEmpty ? "unfiled" : choice.id)).id(choice.id)
  }

  private func label(_ title: Text, _ icon: String?, _ active: Bool) -> some View {
    HStack(spacing: 6) {
      if let icon { Image(systemName: icon).imageScale(.small) }
      title.lineLimit(1)
    }
    .font(.subheadline.weight(.semibold)).foregroundStyle(active ? Palette.background : Palette.ink)
    .padding(.horizontal, 15).frame(minHeight: 40).background(active ? Palette.ink : Palette.chip, in: Capsule())
    .frame(minHeight: 44).contentShape(Capsule())
    .animation(.easeOut(duration: 0.2), value: active)
  }
}

private struct EmptyScope: View {
  let folder: String
  let showAll: () -> Void

  var body: some View {
    VStack(spacing: 8) {
      switch folder {
      case "favorites":
        Text("No favorites yet").font(.headline)
        Text("Tap the star on a cover to save a video or series.").foregroundStyle(.secondary)
      case "": Text("No unfiled videos").font(.headline)
      case LibraryScope.device: Text("No videos yet").font(.headline)
      default:
        Text("This folder is empty").font(.headline)
        Text("Use the video menu to move videos here.").foregroundStyle(.secondary)
      }
      Button("View all videos", action: showAll).frame(minHeight: 44).accessibilityIdentifier("library.showAll")
    }.multilineTextAlignment(.center).padding(28).frame(maxWidth: .infinity)
  }
}

/// Three ways in, each saying what it leads to.
struct LibraryWelcome: View {
  let open: () -> Void
  let connect: () -> Void
  let browse: () -> Void

  var body: some View {
    VStack(spacing: 12) {
      KotoliaLogo(height: 148)
      Text("What would you like to watch?").font(.title.bold()).multilineTextAlignment(.center).padding(.vertical, 8)
      choice("film.fill", "Open a video on this device", "Kotolia adds subtitles as it plays", true, open)
        .accessibilityIdentifier("library.openVideo")
      choice("server.rack", "Connect a NAS or media server", "Jellyfin, Plex, WebDAV, SMB and more", false, connect)
        .accessibilityIdentifier("library.connectServer")
      choice("globe", "Watch a video on a website", "Open a link in the browser", false, browse)
        .accessibilityIdentifier("library.openLink")
    }.frame(maxWidth: 480).padding(20).frame(maxWidth: .infinity)
  }

  private func choice(_ icon: String, _ title: LocalizedStringKey, _ hint: LocalizedStringKey, _ primary: Bool,
                      _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 16) {
        Image(systemName: icon).font(.title2).frame(width: 32)
          .foregroundStyle(primary ? Palette.background : Palette.accent)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.headline)
          Text(hint).font(.footnote).opacity(0.74)
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 0)
      }
      .foregroundStyle(primary ? Palette.background : Palette.ink).padding(.horizontal, 18).padding(.vertical, 16)
      .background(primary ? Palette.accent : Palette.chip, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .contentShape(Rectangle())
    }.buttonStyle(PressStyle()).accessibilityElement(children: .combine)
  }
}
