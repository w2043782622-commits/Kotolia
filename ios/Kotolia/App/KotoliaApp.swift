import SwiftUI

@main
struct KotoliaApp: App {
  @UIApplicationDelegateAdaptor private var playbackDelegate: PlaybackAppDelegate
  init() {
    let defaults = UserDefaults.standard
    if let value = [
         AppLanguage.text("legacy_system"): "system",
         AppLanguage.text("legacy_dark"): "dark",
         AppLanguage.text("legacy_light"): "light",
       ][defaults[.theme]] {
      defaults[.theme] = value
    }
  }
  @Environment(\.scenePhase) private var scene
  @StateObject private var store = LibraryStore()
  @StateObject private var remote = RemoteShelves()
  /// Kept here so the way through the library survives a film.
  @StateObject private var pages = LibraryPages()
  @AppStorage(.appLanguage) private var appLanguage: AppLanguage
  @AppStorage(.theme) private var theme: String
  @State private var tab = 1
  @State private var libraryFolder = "all"
  @State private var explorePath: [ExploreRoute] = []
  private var watching: Bool { store.webCaptionSource.isEmpty && store.selectedMedia != nil && store.openingCover == nil }
  var body: some Scene {
    WindowGroup {
      ZStack(alignment: .top) {
        let playback = store.webCaptionSource.isEmpty ? store.selectedMedia : nil
        if playback == nil, let page = store.browser {
          BrowserView(page: page, openTab: { destination in
            if destination == 0 { explorePath.removeAll() }
            tab = destination
            page.close()
          }, path: $explorePath).id(ObjectIdentifier(page))
        } else if playback == nil || store.openingCover != nil {
          TabView(selection: $tab) {
            ExploreView(path: $explorePath).tabItem { Label("Browser", systemImage: "globe") }.tag(0)
            LibraryView(folder: $libraryFolder,
                        openBrowser: { tab = 0 })
              .tabItem { Label("Library", systemImage: "play.rectangle.fill") }.tag(1)
            SettingsView(openServer: { libraryFolder = $0; pages.stack = []; tab = 1 }).tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(2)
          }.id(appLanguage)
            .allowsHitTesting(playback == nil)
            .accessibilityHidden(playback != nil)
        }
        if let media = playback {
          PlaybackHost(media: media)
        }
        if !store.note.isEmpty {
          Text(store.note).font(.callout).lineLimit(3).padding().background(
            .thickMaterial, in: Capsule()
          )
          .shadow(color: .black.opacity(0.1), radius: 8).padding(.horizontal)
          .onTapGesture { store.note = "" }
          .task(id: store.note) {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { store.note = "" }
          }
        }
      }
      .environmentObject(store).environmentObject(remote).environmentObject(pages)
      .onChange(of: scene) { phase in
        if phase == .active { Diagnostics.event("app.foreground") }
        if phase == .background { Diagnostics.event("app.background") }
      }
      .environment(\.locale, appLanguage.locale)
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
        Diagnostics.event("app.memory_pressure")
        store.launch { _ = try await Core.call(.releaseTranslation) }
      }
      // The lights go down with the film, once the page behind it is out of sight. Dialogs and menus then belong to the room.
      .preferredColorScheme(watching ? .dark : theme == "dark" ? .dark : theme == "light" ? .light : nil)
      .tint(Palette.accent)
      #if DEBUG
        .onAppear {
          if ProcessInfo.processInfo.arguments.contains("-fixture-stream") {
            store.launch {
              let id = try await Core.call(.addLink(url: "http://127.0.0.1:18764/test.m3u8", title: "Test HLS")).identifier
              try await store.reload()
              if let item = store.media.first(where: { $0.identifier == id }) { store.select(item) }
              store.listen(CaptionStart(position: 0, bilingual: true, includeAllLanguages: true))
            }
          } else if ProcessInfo.processInfo.arguments.contains("-fixture-inbox") {
            store.importVideo(URL.documentsDirectory.appending(path: "Inbox/temporary.mp4"))
          } else if ProcessInfo.processInfo.arguments.contains("-fixture") {
            store.importVideo(URL.documentsDirectory.appending(path: "clip.mp4"))
          }
        }
      #endif
    }
  }
}
