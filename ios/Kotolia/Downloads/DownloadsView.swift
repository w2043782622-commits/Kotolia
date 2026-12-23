import SwiftUI

private func amount(_ bytes: Int) -> String { bytes == 0 ? "0 B" : sizeLabel(bytes) }

/// One line in the timeline: a transfer sits at the time it began, a saved film at the time it finished.
private enum DownloadEntry: Identifiable {
  case transfer(DownloadRecord)
  case saved(MediaRecord)

  var id: String {
    switch self {
    case .transfer(let task): task.id
    case .saved(let video): video.id
    }
  }

  var date: Date {
    let seconds: Int
    switch self {
    case .transfer(let task): seconds = task.createdAt
    case .saved(let video): seconds = video.downloadedAt
    }
    return Date(timeIntervalSince1970: Double(seconds))
  }
}

/// Everything downloaded or on its way, newest first, under the day it belongs to.
struct DownloadsView: View {
  @EnvironmentObject var store: LibraryStore
  @Environment(\.locale) private var locale
  @State private var adding: Record?
  @State private var removing: Record?
  @State private var sizes: [String: Int] = [:]
  @State private var free: Int?
  /// Moves on at midnight so that "Today" stays true.
  @State private var today = Date()

  var body: some View {
    let finished = Array(store.media.lazy.map(MediaRecord.init).filter { $0.downloaded })
    let entries = store.state.downloads.map(DownloadEntry.transfer)
      + finished.map(DownloadEntry.saved)
    let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 24) {
        if entries.isEmpty {
          EmptyState(icon: "arrow.down.circle", title: "No downloads yet",
                     hint: "Tap Download in the player or the browser’s video list.")
        }
        if !finished.isEmpty { SavedSpace(used: sizes.values.reduce(0, +), free: free) }
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
          VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: dayTitle(day, today: today, locale: locale)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 10) {
              ForEach((days[day] ?? []).sorted { $0.date > $1.date }) { entry in
                switch entry {
                case .transfer(let task): DownloadRow(task: task)
                case .saved(let video):
                  SavedFilm(item: video, size: sizes[entry.id],
                            add: { adding = video.row }, remove: { removing = video.row })
                }
              }
            }
          }
        }
      }.padding(.horizontal, 20).padding(.vertical, 10)
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Date() }
    .task(id: finished.map(\.id)) {
      let files = finished.map { ($0.id, Core.root.appending(path: $0.path)) }
      (sizes, free) = await Task.detached(priority: .utility) {
        let sizes = files.map { ($0.0, (try? $0.1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let volume = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return (Dictionary(sizes, uniquingKeysWith: { first, _ in first }), Int(volume?.volumeAvailableCapacityForImportantUsage ?? 0))
      }.value
    }
    .background(Palette.background.ignoresSafeArea())
    .navigationTitle(AppLanguage.text("Downloads")).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      NavigationLink { DownloadSettings() } label: { Label("Download settings", systemImage: "slider.horizontal.3") }
        .accessibilityIdentifier("downloads.settings")
    }
    .seriesPicker(video: $adding)
    .alert("Remove video and subtitles?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
           presenting: removing) { film in
      Button("Remove", role: .destructive) { store.change(.deleteMedia(film.identifier)) }
      Button("Cancel", role: .cancel) {}
    } message: { Text(String(format: AppLanguage.text("The copy of %@ in Kotolia will be deleted."), $0.s("title"))) }
  }
}

/// How much the saved films take up beside what is still free.
private struct SavedSpace: View {
  let used: Int
  let free: Int?

  var body: some View {
    let share = free.map { max(0.02, Double(used) / Double(max(1, used + $0))) } ?? 0
    HStack(spacing: 12) {
      Label { Text(verbatim: free == nil ? " " : sizeLabel(used)).foregroundStyle(.primary) } icon: {
        Image(systemName: "internaldrive").foregroundStyle(Palette.accent)
      }.font(.subheadline.weight(.semibold).monospacedDigit())
      ProgressLine(amount: share)
      if let free {
        Text(String(format: AppLanguage.text("%@ free"), sizeLabel(free))).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 16).frame(minHeight: 48)
    .background(Palette.surface, in: Capsule())
    .accessibilityElement(children: .combine)
  }
}

private struct SavedFilm: View {
  @EnvironmentObject private var store: LibraryStore
  let item: MediaRecord
  let size: Int?
  let add: () -> Void
  let remove: () -> Void

  var body: some View {
    let detail = [item.row.isEpisode ? String(format: AppLanguage.text("Episode %d"), item.episode) : nil,
                  size.flatMap { $0 > 0 ? sizeLabel($0) : nil }].compactMap { $0 }.joined(separator: " · ")
    HStack(spacing: 0) {
      Button { store.openMedia(item.row) } label: {
        HStack(spacing: 14) {
          VideoCover(item: item.row, fills: true).frame(width: 112, height: 70)
            .overlay(alignment: .bottom) { if item.row.watched > 0 { WatchedBar(amount: item.row.watched).padding(7) } }
          VStack(alignment: .leading, spacing: 5) {
            Text(item.row.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(2)
              .multilineTextAlignment(.leading)
            if !detail.isEmpty { Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityHint("Play")
      Menu {
        Button(action: add) {
          if item.row.isEpisode { Label("Edit episode", systemImage: "pencil") }
          else { Label("Add to series", systemImage: "rectangle.stack.badge.plus") }
        }
        Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
      } label: {
        Label("Video options", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
      }.accessibilityIdentifier("downloads.videoOptions")
    }
    .padding(.leading, 10).padding(.vertical, 10).padding(.trailing, 4)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
  }
}

private struct DownloadRow: View {
  @EnvironmentObject var store: LibraryStore
  let task: DownloadRecord
  @State private var removing = false

  var body: some View {
    if let session = store.transfers.first(where: { $0.key == task.id }) {
      ActiveDownload(session: session, film: film)
    } else {
      let source = try? PlaybackDownload.mediaURL(task.url)
      let failed = task.failed
      let ready = source != nil
      DownloadCard(film: film, status: failed ? AppLanguage.text("Download failed") : AppLanguage.text("Paused"), failed: failed,
        bytes: task.bytes, total: task.total,
        segments: task.segments, count: task.count,
        play: ready && store.canDownload ? { if let source { store.downloadVideo(source, title: task.title, key: task.id, play: true) } } : nil) {
          Menu {
            Button(role: .destructive) { removing = true } label: { Label("Remove download", systemImage: "trash") }
          } label: { RoundIcon(name: "ellipsis") }.accessibilityLabel("Download options")
          Button {
            if let source { store.downloadVideo(source, title: task.title, key: task.id) }
          } label: { RoundIcon(name: failed ? "arrow.clockwise" : "arrow.down", strong: true) }
            .disabled(!ready).accessibilityLabel(failed ? AppLanguage.text("Retry") : AppLanguage.text("Resume"))
        }
        .alert("Remove download?", isPresented: $removing) {
          Button("Remove", role: .destructive) {
            guard !store.transfers.contains(where: { $0.key == task.id }) else { return }
            store.cleanDownload(task.id)
            store.change(.cancelDownload(task.id, url: task.url))
          }
          Button("Cancel", role: .cancel) {}
        } message: { Text("This clears the cached data.") }
    }
  }

  /// The title being saved, so its artwork can stand for the download.
  private var film: Record {
    var item = store.playableMedia.first { !$0.s("url").isEmpty && $0.s("url") == task.url } ?? ["id": task.id]
    if !task.title.isEmpty { item["title"] = task.title }
    return item
  }
}

private struct ActiveDownload: View {
  @EnvironmentObject var store: LibraryStore
  @ObservedObject var session: PlaybackDownload
  let film: Record

  var body: some View {
    DownloadCard(film: film,
      status: session.queued ? AppLanguage.text("Queued") : session.finalizing ? AppLanguage.text("Saving…") : String(format: AppLanguage.text("Downloading · %@/s"), amount(session.speed)),
      failed: false, bytes: session.bytes, total: session.total, segments: session.segments, count: session.count,
      // Opening is possible before the first bytes arrive. The player then waits for them.
      play: session.queued || session.finalizing || session.plainTransfer ? nil
        : { store.downloadVideo(session.source, title: session.title, play: true) }) {
        if !session.finalizing {
          Button { session.worker?.cancel() } label: { RoundIcon(name: "pause.fill", strong: true) }.accessibilityLabel("Pause")
        }
      }
  }
}

private struct RoundIcon: View {
  let name: String
  var strong = false
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    Image(systemName: name).font(.system(size: 14, weight: .bold))
      .foregroundStyle(strong ? Palette.accent : Color.secondary)
      .frame(width: 36, height: 36)
      .background(strong ? Palette.accent.opacity(0.13) : Color.primary.opacity(0.06), in: Circle())
      .frame(width: 44, height: 44).contentShape(Circle()).opacity(enabled ? 1 : 0.4)
  }
}

private struct ProgressLine: View {
  let amount: Double
  var color = Palette.accent
  var body: some View {
    Capsule().fill(.primary.opacity(0.1)).frame(height: 5)
      .overlay { GeometryReader { bar in Capsule().fill(color).frame(width: bar.size.width * min(1, max(0, amount))) } }
      .clipShape(Capsule()).animation(.smooth(duration: 0.4), value: amount).accessibilityHidden(true)
  }
}

/// The picture opens the film, the line below shows how far it is, and one round button moves it on or stops it.
private struct DownloadCard<Actions: View>: View {
  let film: Record
  let status: String
  let failed: Bool
  let bytes, total, segments, count: Int
  let play: (() -> Void)?
  @ViewBuilder let actions: () -> Actions

  private var detail: String {
    if total > 0 { return "\(amount(bytes)) / \(amount(total))" }
    if count > 0 { return String(format: AppLanguage.text("%@/%@ segments"), String(segments), String(count)) }
    return bytes > 0 ? amount(bytes) : ""
  }

  var body: some View {
    let progress = count > 0 ? Double(segments) / Double(count) : total > 0 ? Double(bytes) / Double(total) : nil
    HStack(spacing: 14) {
      Button { play?() } label: {
        VideoCover(item: film, fills: true).frame(width: 112, height: 70)
          .overlay {
            if play != nil {
              Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(.black.opacity(0.5), in: Circle())
            }
          }
      }.buttonStyle(PressStyle()).disabled(play == nil).accessibilityLabel("Play").accessibilityIdentifier("downloads.play")
      VStack(alignment: .leading, spacing: 5) {
        Text(film.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
        Text(status).font(.caption.monospacedDigit()).foregroundStyle(failed ? Color.red : Color.secondary).lineLimit(1)
        ProgressLine(amount: progress ?? 0, color: failed ? .red : Palette.accent).padding(.top, 2)
        HStack(spacing: 6) {
          if let progress { Text(verbatim: "\(min(100, Int(progress * 100)))%").fontWeight(.semibold) }
          Text(detail).foregroundStyle(.secondary)
        }.font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
      }.frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: -4) { actions() }.buttonStyle(.plain)
    }
    .padding(.leading, 10).padding(.vertical, 10).padding(.trailing, 8)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
  }
}
