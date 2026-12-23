import SwiftUI
import WebKit

struct BrowserToolbar: View {
  @ObservedObject var page: BrowserPage
  let openTab: (Int) -> Void
  let editAddress: () -> Void
  let videos: () -> Void
  let history: () -> Void
  let tabs: () -> Void
  let downloads: () -> Void
  @AppStorage("inlinePlayer") private var inlinePlayer = true
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("blockAds") private var blockAds = false
  @State private var destination: BookmarkDestination?

  private var saved: Record? {
    store.state.list("bookmarks").first { $0.urlKey == page.current.absoluteString }
  }

  private var found: Bool { !page.videos.isEmpty || !page.info.list("subtitles").isEmpty }

  var body: some View {
    HStack(spacing: 0) {
      if !page.compact {
        // At the start of a tab's history, back returns to the browser's front page.
        icon("Go back", "chevron.backward") {
          if page.web.canGoBack { page.web.goBack() } else { page.close() }
        }.accessibilityIdentifier("browser.back").transition(.identity)
      }
      Button(action: page.compact ? page.showControls : editAddress) {
        Text(page.current.host ?? AppLanguage.text("Web page"))
          .font(.subheadline).lineLimit(1).truncationMode(.middle)
          .padding(.horizontal, page.compact ? 16 : 4)
          .frame(maxWidth: page.compact ? nil : .infinity, minHeight: 44)
          .contentShape(Rectangle())
      }
      .accessibilityLabel(page.compact ? AppLanguage.text("Show browser controls") : AppLanguage.text("Edit address"))
      .accessibilityValue(page.current.host ?? "")
      .accessibilityIdentifier(page.compact ? "browser.expand" : "browser.edit")
      if !page.compact {
        if found {
          icon("Web video", "play.rectangle.fill", action: videos).foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("browser.videos").transition(.scale(scale: 0.6).combined(with: .opacity))
        }
        Button(action: tabs) {
          Text(verbatim: store.webTabs.count > 99 ? "99+" : String(store.webTabs.count))
            .font(.caption2.bold()).frame(width: 21, height: 21)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(lineWidth: 1.8)).frame(width: 44, height: 44)
        }.accessibilityLabel("Tabs").accessibilityValue(String(store.webTabs.count))
          .accessibilityIdentifier("browser.tabs")
        more.transition(.identity)
      }
    }
    .buttonStyle(.plain)
    .padding(page.compact ? 0 : 4)
    .clipShape(Capsule())
    .modifier(BrowserGlass(opaque: opaque))
    .shadow(color: .black.opacity(0.14), radius: 12, y: 3)
    .frame(maxWidth: 600)
    .padding(.horizontal, 12).padding(.bottom, 8)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: page.compact)
    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: found)
    .onChange(of: inlinePlayer) { _ in Task { await page.scan() } }
    .sheet(item: $destination) { BookmarkDestinations(destination: $0) }
  }

  private var more: some View {
    Menu {
      ControlGroup {
        if page.web.canGoForward {
          Button { page.web.goForward() } label: { Label("Go forward", systemImage: "chevron.forward") }
        }
        Button { page.web.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
        if let saved {
          Button { store.change("removeBookmark", ["id": saved.identifier]) } label: {
            Label("Remove bookmark", systemImage: "bookmark.fill")
          }
        } else {
          Button(action: bookmark) { Label("Bookmark page", systemImage: "bookmark") }
        }
        ShareLink(item: page.current) { Label("Share page", systemImage: "square.and.arrow.up") }
      }
      Section {
        if !found {
          Button(action: videos) { Label("Web video", systemImage: "play.rectangle") }.accessibilityIdentifier("browser.videos")
        }
        if let saved, !store.state.list("bookmarkFolders").isEmpty {
          Button { destination = .moveBookmark(saved) } label: { Label("Move to folder", systemImage: "folder") }
        }
        Button { page.web.findInteraction?.presentFindNavigator(showingReplace: false) } label: {
          Label("Find on page", systemImage: "magnifyingglass")
        }
        Button { UIPasteboard.general.url = page.current } label: { Label("Copy link", systemImage: "doc.on.doc") }
        Button(action: history) { Label("Recent pages", systemImage: "clock") }
        Button(action: downloads) {
          Label("Downloads", systemImage: "arrow.down.circle")
          if !store.state.list("tasks").isEmpty { Text(verbatim: String(store.state.list("tasks").count)) }
        }.accessibilityIdentifier("browser.downloads")
      }
      Section {
        Toggle(isOn: $inlinePlayer) { Label("Kotolia Player", systemImage: "play.tv") }
        Toggle(isOn: $blockAds) { Label("Ad Blocking", systemImage: "shield") }
      }
      ControlGroup {
        Button { openTab(0) } label: { Label("Browser", systemImage: "globe") }
        Button { openTab(1) } label: { Label("Library", systemImage: "play.rectangle.fill") }
        Button { openTab(2) } label: { Label("Settings", systemImage: "gearshape.fill") }
      }
    } label: {
      Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .menuOrder(.fixed)
    .accessibilityIdentifier("browser.more")
  }

  private func bookmark() {
    let title = page.web.title ?? page.current.host ?? AppLanguage.text("Web page")
    let entry: Record = ["url": page.current.absoluteString, "title": title]
    if store.state.list("bookmarkFolders").isEmpty { store.change("saveBookmark", entry) }
    else { destination = .save(entry) }
  }

  private func icon(_ label: LocalizedStringKey, _ image: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(label, systemImage: image).labelStyle(.iconOnly)
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }
  }
}

private struct BrowserGlass: ViewModifier {
  let opaque: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if opaque {
      content.background(Color(uiColor: .secondarySystemBackground), in: Capsule())
    } else if #available(iOS 26, *) {
      content.glassEffect(.regular, in: Capsule())
    } else {
      content.background(.thickMaterial, in: Capsule())
    }
  }
}
