import SwiftUI

struct SettingsView: View {
  private enum Page: String, Hashable {
    case appearance, playback, subtitles, models, browser, servers, downloads, about
  }

  @AppStorage("target") private var target = "zh-CN"
  @AppStorage("autoTranslate") private var autoTranslate = true
  @AppStorage("subtitleMode") private var mode = "bilingual"
  /// Shows one server in the library.
  let openServer: (String) -> Void
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.colorScheme) private var scheme
  @State private var page: Page?

  private var selection: Binding<Page?> {
    Binding(get: { page ?? (widthClass == .regular ? .subtitles : nil) }, set: { page = $0 })
  }

  var body: some View {
    NavigationSplitView {
      Group {
        if #available(iOS 17, *), widthClass == .regular {
          sidebar.contentMargins(.top, 0, for: .scrollContent)
        } else {
          sidebar
        }
      }
      .listStyle(.insetGrouped)
      // A split-view sidebar otherwise swaps the contrast of the row and
      // canvas relative to a Form. Match the detail in either appearance.
      .scrollContentBackground(.hidden)
      .background(Palette.background.ignoresSafeArea())
      .navigationTitle("Settings")
      .onAppear { remote.refresh() }
    } detail: {
      NavigationStack {
        switch page ?? .subtitles {
        case .appearance: AppearanceSettings()
        case .playback: PlaybackSettings()
        case .subtitles: TranslationSettings()
        case .models: ModelsView()
        case .browser: BrowserSettings()
        case .servers: ServerList(open: openServer)
        case .downloads: DownloadsView()
        case .about: AboutSettings()
        }
      }
      .id(page ?? .subtitles)
    }
    .navigationSplitViewStyle(.balanced)
  }

  private var subtitleSummary: String {
    let creation = AppLanguage.text("Manual generation")
    guard autoTranslate && mode != "original" else { return creation }
    let translation = String(format: AppLanguage.text("Translate to %@"), SubtitleLanguage.title(target))
    return creation + " · " + translation
  }

  private var serverSummary: String {
    remote.shelves.isEmpty ? AppLanguage.text("Jellyfin, Plex, WebDAV, SMB and more")
      : ListFormatter.localizedString(byJoining: remote.shelves.map(\.server.name))
  }

  private var downloadSummary: String {
    if let first = store.transfers.first(where: { !$0.completed }) {
      return String(format: AppLanguage.text("Downloading %@"), "\(first.percent)%")
    }
    let saved = store.media.count { $0.s("kind") == "downloaded" }
    return saved > 0 ? String(format: AppLanguage.text("Downloaded · %@"), String(saved)) : AppLanguage.text("Download tasks and saved videos")
  }

  private var sidebar: some View {
    List(selection: selection) {
      ActiveTasks()
      Section {
        link(.appearance, title: "Appearance and language", icon: "circle.lefthalf.filled",
             detail: AppLanguage.text("Theme and app language"))
        link(.playback, title: "Playback", icon: "play.circle",
             detail: AppLanguage.text("Gestures, speed and rotation"))
        link(.subtitles, title: "Subtitles and translation", icon: "captions.bubble", detail: subtitleSummary)
        link(.models, title: "Models and services", icon: "cpu", detail: store.resourceSummary)
      }
      // Where films come from and where they are kept.
      Section {
        link(.servers, title: "My servers", icon: "server.rack", detail: serverSummary)
        link(.downloads, title: "Downloads", icon: "arrow.down.circle", detail: downloadSummary)
        link(.browser, title: "Browser", icon: "globe", detail: AppLanguage.text("Video scripts and browsing history"))
      }
      Section {
        NavigationLink(value: Page.about) {
          Label("About Kotolia", systemImage: "info.circle")
        }
          .accessibilityIdentifier("settings.about")
          .listRowBackground(Palette.surface)
        DiagnosticExport()
          .listRowBackground(Palette.surface)
      }
    }
  }

  private func link(_ page: Page, title: LocalizedStringKey, icon: String, detail: String) -> some View {
    let selected = widthClass == .regular && selection.wrappedValue == page
    return NavigationLink(value: page) {
      SettingsRowLabel(title: title, detail: detail, icon: icon, selected: selected)
    }
    .listRowBackground(
      Palette.surface
        .overlay { if selected { Color.accentColor.opacity(scheme == .dark ? 0.22 : 0.11) } }
    )
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("settings.\(page.rawValue)")
  }
}

struct SettingsRowLabel: View {
  let title: LocalizedStringKey
  let detail: String
  let icon: String
  var selected = false

  var body: some View {
    Label {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          Text(title).foregroundStyle(Color.primary)
          Text(detail).font(.footnote).foregroundStyle(Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if selected {
          Spacer(minLength: 0)
          Image(systemName: "checkmark").foregroundStyle(Color.accentColor).accessibilityHidden(true)
        }
      }.padding(.vertical, 3)
    } icon: {
      Image(systemName: icon).foregroundStyle(Color.accentColor)
    }
  }
}

private struct AppearanceSettings: View {
  @AppStorage(AppLanguage.key) private var appLanguage = AppLanguage.system
  @AppStorage("theme") private var theme = "system"

  var body: some View {
    PageForm {
      Picker("Appearance", selection: $theme) {
        Text("System").tag("system")
        Text("Light").tag("light")
        Text("Dark").tag("dark")
      }
      .accessibilityIdentifier("appearance")
      Picker("App language", selection: $appLanguage) {
        Text("Follow system").tag(AppLanguage.system)
        Text("language_chinese_native").tag(AppLanguage.chinese)
        Text(verbatim: "English").tag(AppLanguage.english)
        Text("language_japanese_native").tag(AppLanguage.japanese)
      }
      .accessibilityIdentifier("appLanguage")
    }
    .navigationTitle("Appearance and language")
    .navigationBarTitleDisplayMode(.inline)
  }
}
