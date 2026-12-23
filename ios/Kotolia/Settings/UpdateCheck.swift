import SwiftUI

struct AboutSettings: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.openURL) private var openURL
  @State private var checking = false
  @State private var update: IOSRelease.Update?
  private static let installed = Bundle.main.url(forResource: "VERSION", withExtension: "txt")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
    ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")

  var body: some View {
    PageList {
      Section {
        VStack(spacing: 10) {
          KotoliaLogo(height: 90)
          Text(verbatim: "Kotolia").font(.title.bold())
          Text(String(format: AppLanguage.text("Current version %@"),
                      Self.installed.components(separatedBy: "-")[0]))
            .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .listRowBackground(Color.clear)
      }
      Section {
        checkButton
        Link(destination: URL(string: "https://github.com/QRICHQ/Kotolia")!) {
          Label("GitHub repository", systemImage: "arrow.up.right.square")
        }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("About Kotolia")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var checkButton: some View {
    Button { checking = true } label: {
      HStack {
        Label(LocalizedStringKey(checking ? "Checking for updates…" : "Check for updates"),
              systemImage: "arrow.triangle.2.circlepath")
        Spacer()
        if checking { ProgressView() }
      }
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("settings.update")
    .disabled(checking)
    .task(id: checking) {
      guard checking else { return }
      defer { checking = false }
      do {
        let result = try await IOSRelease.check(installed: Self.installed)
        guard !Task.isCancelled else { return }
        if let result { update = result }
        else { store.note = AppLanguage.text("No newer iOS release is available") }
      } catch {
        if !Task.isCancelled { store.note = AppLanguage.text("Could not check for updates. Try again later.") }
      }
    }
    .alert(item: $update) { release in
      Alert(
        title: Text(String(format: AppLanguage.text("Kotolia %@ is available"), release.version)),
        message: Text("The IPA on GitHub is unsigned. You need to sign it before installing."),
        primaryButton: .default(Text("View on GitHub")) {
          openURL(release.page) { opened in
            if !opened { store.note = AppLanguage.text("Could not open GitHub.") }
          }
        },
        secondaryButton: .cancel(Text("Cancel"))
      )
    }
  }
}
