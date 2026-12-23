import SwiftUI

/// Keep the sheet and its draft open when a write fails.
@MainActor
final class SeriesWrite: ObservableObject {
  @Published private(set) var busy = false
  @Published var failure: String?

  func run(_ store: LibraryStore, _ operation: String, _ request: Record,
           success: @escaping (Record) -> Void = { _ in }) {
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        let result = try await Core.call(operation, request)
        try await store.reload()
        success(result)
      } catch {
        failure = failureMessage(error)
      }
    }
  }
}

extension View {
  func seriesWriteStatus(_ write: SeriesWrite) -> some View {
    disabled(write.busy)
      .interactiveDismissDisabled(write.busy)
      .alert(write.failure ?? "", isPresented: Binding(
        get: { write.failure != nil }, set: { if !$0 { write.failure = nil } }
      )) { Button("Close", role: .cancel) {} }
  }
}

enum EpisodeNumbers {
  static func next(in videos: [Record], seriesID: String) -> Int {
    let last = videos.lazy.filter { $0.s("seriesId") == seriesID }.map { $0.n("episode") }.max() ?? 0
    return last + 1
  }

  static func valid(_ start: String, count: Int = 1) -> Bool {
    guard let value = Int(start), (1...9999).contains(value) else { return false }
    return count <= 10000 - value
  }
}

struct EpisodeNumberField: View {
  @Binding var number: String
  var count = 1

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(count > 1 ? AppLanguage.text("Starting episode") : AppLanguage.text("Episode number"))
        Spacer()
        TextField("Episode number", text: $number)
          .keyboardType(.numberPad).multilineTextAlignment(.trailing)
          .monospacedDigit().frame(maxWidth: 88, minHeight: 36)
          .accessibilityIdentifier("series.number")
      }
      if !number.isEmpty && !EpisodeNumbers.valid(number, count: count) {
        Text("Check the episode numbers. Use numbers from 1 to 9999.").font(.footnote).foregroundStyle(.red)
      }
    }
  }
}

struct SeriesEditor: View {
  let editing: Record
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @StateObject private var write = SeriesWrite()
  @State private var name: String
  @State private var folder: String

  init(editing: Record) {
    self.editing = editing
    _name = State(initialValue: editing.s("title"))
    _folder = State(initialValue: editing.s("folder"))
  }

  var body: some View {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    NavigationStack {
      PageForm {
        TextField("Series title", text: $name).submitLabel(.done)
          .accessibilityIdentifier("series.title")
        if trimmed.utf8.count > 180 {
          Text("Shorten the series title.").font(.footnote).foregroundStyle(.red)
        }
        let folders = store.state.list("folders")
        if !folders.isEmpty {
          Picker("Folder", selection: $folder) {
            Text("Unfiled").tag("")
            ForEach(folders, id: \.identifier) { item in
              Text(item.s("title")).tag(item.identifier)
            }
          }
        }
      }
      .navigationTitle("Edit series").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            write.run(store, "series", ["id":editing.identifier, "title":trimmed, "folder":folder]) { _ in dismiss() }
          }.disabled(trimmed.isEmpty || trimmed.utf8.count > 180)
        }
      }
    }
    .seriesWriteStatus(write)
  }
}

struct SeriesPicker: View {
  let video: Record
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @State private var creating = false

  var body: some View {
    NavigationStack {
      PageList {
        Section { SeriesVideoLabel(item: video) }
        Section {
          Button { creating = true } label: {
            Label("New series", systemImage: "plus")
          }.accessibilityIdentifier("series.createInstead")
          ForEach(store.state.list("series"), id: \.identifier) { show in
            NavigationLink {
              AssignEpisode(video: video, show: show) { dismiss() }
            } label: {
              HStack {
                Label(show.s("title"), systemImage: "rectangle.stack")
                if show.identifier == video.collectionID {
                  Spacer()
                  Text("Edit episode number").font(.footnote).foregroundStyle(.secondary)
                }
              }
            }
          }
        } header: {
          Text("Series")
        } footer: {
          if video.isEpisode { Text("Choose a different series to move this video.") }
        }
      }
      .navigationTitle(video.isEpisode ? AppLanguage.text("Edit episode") : AppLanguage.text("Add to series"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .newSeriesDialog(isPresented: $creating, folder: video.s("folder"), video: video) { _ in dismiss() }
  }
}

private struct AssignEpisode: View {
  let video: Record
  let show: Record
  let finish: () -> Void
  @EnvironmentObject private var store: LibraryStore
  @StateObject private var write = SeriesWrite()
  @State private var number = ""

  private var conflict: Bool {
    guard let value = Int(number) else { return false }
    return store.media.contains {
      $0.collectionID == show.identifier && $0.identifier != video.identifier && $0.n("episode") == value
    }
  }

  var body: some View {
    let current = video.collectionID == show.identifier
    PageForm {
      Section {
        SeriesVideoLabel(item: video)
        EpisodeNumberField(number: $number)
        if conflict { Text("Episode number already in use").font(.footnote).foregroundStyle(.red) }
      } header: { Text(show.s("title")).textCase(nil) }
    }
    .navigationTitle(current ? AppLanguage.text("Edit episode number") : AppLanguage.text("Add to series"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button(current ? AppLanguage.text("Save") : AppLanguage.text("Add")) {
          guard let value = Int(number) else { return }
          write.run(store, "seriesAdd", ["id":show.identifier, "mediaIds":[video.identifier], "episode":value]) { _ in
            finish()
            if !current { store.note = AppLanguage.text("Added to series") }
          }
        }.disabled(!EpisodeNumbers.valid(number) || conflict || (current && Int(number) == video.n("episode")))
          .accessibilityIdentifier("series.assign")
      }
    }
    .onAppear {
      if number.isEmpty {
        number = String(current ? video.n("episode") : EpisodeNumbers.next(in: store.media, seriesID: show.identifier))
      }
    }
    .seriesWriteStatus(write)
  }
}
