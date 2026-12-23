import SwiftUI

struct LibrarySearchPresentation: ViewModifier {
  @Binding var isPresented: Bool
  let wide: Bool
  let open: (MediaServer, Record) -> Void
  @State private var picked: (server: MediaServer, item: Record)?

  @ViewBuilder func body(content: Content) -> some View {
    if wide {
      content.sheet(isPresented: $isPresented, onDismiss: follow) {
        if #available(iOS 18, *) {
          search.presentationSizing(.form)
        } else {
          search
        }
      }
    } else {
      content.fullScreenCover(isPresented: $isPresented, onDismiss: follow) { search }
    }
  }

  private var search: LibrarySearch { LibrarySearch { picked = ($0, $1) } }

  /// What was picked may open a sheet of its own, which has to wait until this page is gone.
  private func follow() {
    guard let next = picked else { return }
    picked = nil
    open(next.server, next.item)
  }
}

private struct LibrarySearch: View {
  let pick: (MediaServer, Record) -> Void
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @StateObject private var servers = ServerSearch()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.dynamicTypeSize) private var typeSize
  @FocusState private var focused: Bool
  @State private var query = ""
  @State private var recent = UserDefaults.standard.stringArray(forKey: historyKey) ?? []
  private static let historyKey = "libraryRecentQueries"

  private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func commit() {
    guard !term.isEmpty else { return }
    recent = recent.recordingQuery(term)
    UserDefaults.standard.set(recent, forKey: Self.historyKey)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Search videos", text: $query)
            .focused($focused).submitLabel(.search).autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit { commit(); focused = false }
            .accessibilityIdentifier("library.query")
          if !query.isEmpty {
            Button { query = ""; focused = true } label: {
              Label("Clear", systemImage: "xmark.circle.fill")
                .labelStyle(.iconOnly).foregroundStyle(.secondary)
                .frame(width: 36, height: 44).contentShape(Rectangle())
            }
          }
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(minHeight: 48)
        .modifier(SearchBackground(opaque: opaque))
        Button("Cancel") { dismiss() }.frame(minHeight: 44)
          .accessibilityIdentifier("library.cancelSearch").keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 16).padding(.vertical, 10)
      List {
        if term.isEmpty {
          history
        } else {
          let here = LibraryContents(store.media, folder: "all", search: term)
          if !remote.shelves.isEmpty {
            SearchHeading(title: AppLanguage.text("source_device"), symbol: "iphone").listRowBackground(Color.clear).listRowSeparator(.hidden)
          }
          results(here)
          ForEach(servers.found) { matches in
            ServerResults(matches: matches) { item in
              commit()
              pick(matches.server, item)
              dismiss()
            }
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .id(term.isEmpty)
    }
    .task(id: term) { await servers.look(for: term, on: remote.shelves.map(\.server)) }
    .background(Palette.background.ignoresSafeArea())
    .onAppear { focused = true }
  }

  @ViewBuilder private var history: some View {
    if recent.isEmpty {
      Text(remote.shelves.isEmpty ? AppLanguage.text("Search your library by title or episode")
        : AppLanguage.text("Search this device and every connected server"))
        .font(.subheadline).foregroundStyle(.secondary)
        .listRowSeparator(.hidden).listRowBackground(Color.clear)
    } else {
      HStack {
        Text("Recent searches").font(.headline).accessibilityAddTraits(.isHeader)
        Spacer()
        Button("Clear") {
          recent = []
          UserDefaults.standard.removeObject(forKey: Self.historyKey)
        }.buttonStyle(.borderless).accessibilityIdentifier("library.clearRecent")
      }.listRowBackground(Color.clear).listRowSeparator(.hidden)
      ForEach(recent, id: \.self) { value in
        Button { query = value; focused = true } label: {
          Label { Text(value).lineLimit(1).foregroundStyle(.primary) } icon: {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
          }.frame(minHeight: 36)
        }.listRowBackground(Color.clear)
      }
    }
  }

  @ViewBuilder private func results(_ matches: LibraryContents) -> some View {
    if matches.isEmpty {
      Text("No matching videos").foregroundStyle(.secondary)
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
    ForEach(matches.videos, id: \.collectionID) { first in
      let rows = matches.episodes[first.collectionID] ?? []
      if rows.count > 1 {
        Text(first.displayTitle).font(.headline).accessibilityAddTraits(.isHeader)
          .listRowBackground(Color.clear).listRowSeparator(.hidden)
      }
      ForEach(rows, id: \.identifier) { item in
        Button {
          commit()
          dismiss()
          store.openMedia(item)
        } label: {
          HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize { VideoCover(item: item).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 5) {
              Text(item.s("title").withoutVideoExtension).font(.body.weight(.medium)).lineLimit(2)
              let detail = [
                item.isEpisode ? String(format: AppLanguage.text("Episode %d"), item.n("episode")) : nil,
                item.n("duration") > 0 ? timeLabel(item.n("duration")) : nil,
              ].compactMap { $0 }.joined(separator: " · ")
              if !detail.isEmpty {
                Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
              }
            }
            Spacer(minLength: 0)
            Image(systemName: "play.circle").font(.title3).foregroundStyle(.tint)
          }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Play").listRowBackground(Color.clear)
      }
    }
  }
}

private struct SearchBackground: ViewModifier {
  let opaque: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26, *), !opaque {
      content.glassEffect(.regular, in: Capsule())
    } else {
      content.background(Palette.surface, in: Capsule())
    }
  }
}
