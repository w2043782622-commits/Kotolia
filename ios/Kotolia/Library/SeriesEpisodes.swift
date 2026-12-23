import SwiftUI

struct SeriesVideoLabel: View {
  let item: Record
  var episode: Int? = nil
  var cover = false
  @Environment(\.dynamicTypeSize) private var typeSize

  private var subtitle: String {
    var parts = [String]()
    if let episode { parts.append(String(format: AppLanguage.text("Episode %d"), episode)) }
    else if item.isEpisode { parts.append(item.displayTitle) }
    if cover { parts.append(AppLanguage.text("Series cover")) }
    let duration = item.n("duration")
    let position = item.n("position")
    if position > 0 && (duration == 0 || position < duration) {
      parts.append(duration > 0 ? String(format: AppLanguage.text("%@ left"), timeLabel(duration - position)) : timeLabel(position))
    } else if duration > 0 {
      parts.append(timeLabel(duration))
    }
    return parts.joined(separator: "   ")
  }

  var body: some View {
    HStack(spacing: 12) {
      if !typeSize.isAccessibilitySize {
        VideoCover(item: item, fills: true).frame(width: 116, height: 72)
          .overlay(alignment: .bottom) { if item.watched > 0 { WatchedBar(amount: item.watched, height: 3).padding(7) } }
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(item.s("title")).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
          .font(.body.weight(.medium)).foregroundStyle(Color.primary)
        if !subtitle.isEmpty {
          Text(subtitle).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(minHeight: 48).contentShape(Rectangle())
  }
}

struct SeriesBatch: View {
  let seriesID: String
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @StateObject private var write = SeriesWrite()
  @State private var selection = [String]()
  @State private var start = ""
  @State private var search = ""

  var body: some View {
    let candidates = store.media.filter { $0.collectionID != seriesID }
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let rows = candidates.filter {
      query.isEmpty || $0.s("title").localizedCaseInsensitiveContains(query)
        || $0.displayTitle.localizedCaseInsensitiveContains(query)
    }
    NavigationStack {
      PageList {
        if candidates.isEmpty {
          Text("No additional videos in the library").foregroundStyle(.secondary)
        } else {
          Section {
            EpisodeNumberField(number: $start, count: selection.count)
          } footer: {
            Text("Choose videos in playback order. Selected episodes will move from their current series.")
          }
          Section {
            if rows.isEmpty { Text("No matching videos").foregroundStyle(.secondary) }
            ForEach(rows, id: \.identifier) { video in
              selectionRow(video)
            }
          }
        }
      }
      .searchable(text: $search, prompt: "Search videos")
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("Add videos").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            guard let number = Int(start), !selection.isEmpty else { return }
            write.run(store, "seriesAdd", ["id": seriesID, "mediaIds": selection, "episode": number]) { _ in
              dismiss()
            }
          }
          .disabled(selection.isEmpty || !EpisodeNumbers.valid(start, count: selection.count))
          .accessibilityIdentifier("series.batchSave")
        }
      }
      .onAppear {
        if start.isEmpty { start = String(EpisodeNumbers.next(in: store.media, seriesID: seriesID)) }
      }
    }
    .seriesWriteStatus(write)
  }

  private func selectionRow(_ video: Record) -> some View {
    let index = selection.firstIndex(of: video.identifier)
    return Button {
      if let index { selection.remove(at: index) } else { selection.append(video.identifier) }
    } label: {
      HStack(spacing: 10) {
        SeriesVideoLabel(item: video)
        if let index {
          Text(String((EpisodeNumbers.valid(start) ? (Int(start) ?? 1) : 1) + index)).font(.footnote.bold().monospacedDigit())
            .foregroundStyle(.white).padding(6).frame(minWidth: 28, minHeight: 28)
            .background(Color.accentColor, in: Capsule())
        } else {
          Image(systemName: "circle").font(.title2).foregroundStyle(.secondary)
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityAddTraits(index == nil ? [] : .isSelected)
  }
}

struct SeriesOrder: View {
  let seriesID: String
  @State var items: [Record]
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @StateObject private var write = SeriesWrite()

  var body: some View {
    NavigationStack {
      PageList {
        Section {
          ForEach(Array(items.enumerated()), id: \.element.identifier) { index, item in
            SeriesVideoLabel(item: item, episode: index + 1)
          }
          .onMove { source, target in items.move(fromOffsets: source, toOffset: target) }
        } header: {
          Text("Drag to reorder. Saving renumbers episodes from 1.").textCase(nil)
        }
      }
      .environment(\.editMode, .constant(.active))
      .navigationTitle("Reorder episodes").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            write.run(store, "seriesOrder", ["id": seriesID, "mediaIds": items.map(\.identifier)]) { _ in dismiss() }
          }.accessibilityIdentifier("series.orderSave")
        }
      }
    }
    .seriesWriteStatus(write)
  }
}
