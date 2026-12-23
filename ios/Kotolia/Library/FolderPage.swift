import SwiftUI

/// A folder or a library opens like every other page of the library: under a scene of its own.
struct FolderPage: View {
  @ObservedObject var level: FolderLevel
  let up: (Int) -> Void
  let open: (Record) -> Void

  var body: some View {
    let lead = level.rows.first { !$0.widePicture.isEmpty || !$0.s("Source").isEmpty }
    PicturePage(title: level.title, picture: lead.map { RemoteTitle.standIn(level.server, $0, wide: true) }, share: 0.36) {
      VStack(alignment: .leading, spacing: 2) {
        trail
        HStack(alignment: .lastTextBaseline) {
          Text(level.title).font(.system(size: 36, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
          Spacer(minLength: 12)
          if level.total > 0 { Text(verbatim: String(level.total)).font(.headline.monospacedDigit()).opacity(0.8) }
        }.padding(.horizontal, 20)
      }
    } content: {
      FolderTitles(level: level, open: open).padding(.horizontal, 20)
    } actions: {
      Button { Task { await level.reload() } } label: { Label("Reload", systemImage: "arrow.clockwise") }.disabled(level.loading)
    }
    .task { await level.open() }
  }

  /// Where this folder sits. Each step leads back to it.
  private var trail: some View {
    let names = [level.server.name] + level.trail.dropLast().map { $0.s("Title") }
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 0) {
        ForEach(Array(names.enumerated()), id: \.offset) { depth, name in
          Button { up(depth) } label: { Text(name).lineLimit(1).padding(.horizontal, 6).frame(minHeight: 40).contentShape(Rectangle()) }
            .accessibilityIdentifier(depth == names.count - 1 ? "server.parent" : "server.trail.\(depth)")
          Image(systemName: "chevron.forward").font(.caption2.bold()).opacity(0.6).accessibilityHidden(true)
        }
      }.font(.subheadline).foregroundStyle(.white.opacity(0.86)).buttonStyle(.plain).padding(.horizontal, 14)
    }
  }
}

/// What a folder holds, with a search field once there is enough to look through.
struct FolderTitles: View {
  @ObservedObject var level: FolderLevel
  let open: (Record) -> Void

  var body: some View {
    let rows = level.visible
    // Posters stand three abreast. Folders and plain files are wide, so names stay readable.
    let portrait = !rows.isEmpty && rows.allSatisfy { !$0.s("Poster").isEmpty } && !(level.trail.isEmpty && rows.allSatisfy(\.isFolder))
    let known = Set(level.trail.map { $0.s("Title") })
    VStack(alignment: .leading, spacing: 14) {
      if level.rows.count > 8 || !level.query.isEmpty {
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Search this folder", text: $level.query).autocorrectionDisabled()
            .textInputAutocapitalization(.never).submitLabel(.search)
        }.padding(.horizontal, 16).frame(minHeight: 46).background(Palette.surface, in: Capsule())
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: portrait ? 102 : 150), spacing: portrait ? 10 : 12, alignment: .top)], spacing: 18) {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, item in
          Button { open(item) } label: { ServerPoster(server: level.server, item: item, wide: !portrait, known: known) }.buttonStyle(PressStyle())
        }
      }
      Group {
        // Titles that are only being checked again need no notice.
        if level.loading && (rows.isEmpty || level.more) { ProgressView() }
        else if !level.error.isEmpty {
          VStack {
            Text(level.error).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try again") { Task { if level.rows.isEmpty { await level.reload() } else { await level.loadMore() } } }.frame(minHeight: 44)
          }
        } else if level.more {
          LazyVStack {
            // Reached by scrolling, so the next page follows without another tap.
            Button("Load more") { Task { await level.loadMore() } }.frame(minHeight: 44)
              .task(id: level.rows.count) { if level.query.isEmpty { await level.loadMore() } }
          }
        } else if rows.isEmpty && !level.loading { Text("No videos in this folder").foregroundStyle(.secondary) }
      }.frame(maxWidth: .infinity).padding(.vertical, 12)
    }
  }
}
