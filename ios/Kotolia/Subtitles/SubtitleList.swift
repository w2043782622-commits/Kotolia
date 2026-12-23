import SwiftUI

/// Retained by the player across full-screen and folded layout transitions.
struct SubtitleCursor: Equatable {
  var query = ""
  var previousQuery = ""
  var position: Int?
  var browsing = false
  var searching = false
  /// The keyboard is open for the search field, so everything else beside the lines makes way.
  var typing = false

  mutating func locate() {
    searching = false
    if !query.isEmpty {
      previousQuery = query
      query = ""
    }
    browsing = false
  }

  mutating func restore() {
    query = previousQuery
    previousQuery = ""
    browsing = true
    searching = true
  }

  /// Filtering can remove the cue that anchors a scrolled lazy stack.
  mutating func reconcileSearch(_ matches: [SubtitleCue]) -> Int? {
    guard searching, !query.isEmpty else { return nil }
    if let position, matches.contains(where: { $0.cueID == position }) { return nil }
    position = matches.first?.cueID
    return position
  }
}

struct SubtitleList: View {
  let timeline: SubtitleTimeline
  let selection: CueSelection
  let offset: Int
  let mode: String
  @Binding var cursor: SubtitleCursor
  let play: (Int) -> Void
  let edit: (SubtitleCue) -> Void
  @EnvironmentObject private var store: LibraryStore
  @AppStorage(.follow) private var follow: Bool
  @AppStorage(.style) private var style: String
  @State private var regenerate: EditItem?
  @State private var retranslate: EditItem?
  @State private var clearCue: EditItem?
  @State private var instructions = ""
  /// The line brought to reading height last, and when that glide ends.
  @State private var held: (cue: Int, until: Date)?
  @FocusState private var typing: Bool
  @Environment(\.accessibilityReduceMotion) private var still

  /// The line to read, or the next one while nobody speaks.
  private var nearest: Int? { selection.location.map { timeline.rows[$0].cueID } }
  private var spoken: Int? { selection.active.first.map { timeline.rows[$0].cueID } }
  private var following: Bool { follow && !cursor.browsing && !cursor.searching }

  /// Where someone browses. While the film is followed the reader alone moves the lines, as two owners pull them apart.
  private var place: Binding<Int?> {
    Binding(get: { following ? nil : cursor.position }, set: { if !following { cursor.position = $0 } })
  }

  var body: some View {
    ScrollViewReader { reader in
      VStack(spacing: 0) {
        if cursor.searching { searchField.transition(.move(edge: .top).combined(with: .opacity)) }
        let active = Set(selection.active.map { timeline.rows[$0].cueID })
        let filtered = cursor.searching ? timeline.filtered(by: cursor.query) : timeline.rows
        ScrollView {
          if filtered.isEmpty {
            Text("No matching subtitles").foregroundStyle(.secondary).padding()
          }
          cueStack(filtered, active: active).padding(.top, 14).padding(.bottom, 200)
        }
        .trackCursor(place)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { gesture in
          if abs(gesture.translation.height) > abs(gesture.translation.width) { cursor.browsing = true }
        })
        .dissolvingEdges()
        .overlay(alignment: .bottom) {
          // The keyboard leaves no room for it beside the search field.
          if !typing && (cursor.browsing || cursor.searching || !follow) { locate(reader) }
         }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: cursor.browsing)
        .onChange(of: spoken) { cue in
          if following, let cue { glide(reader, cue) }
        }
        // The next look around starts from the line being read, not from where the last one ended.
        .onChange(of: following) { active in
          if active { cursor.position = nil }
        }
        .task(id: cursor.searching ? cursor.query : "") { @MainActor in
          guard cursor.searching, !cursor.query.isEmpty else { return }
          // Let the filtered collection replace the previous scroll targets first.
          await Task.yield()
          guard !Task.isCancelled, let cue = cursor.reconcileSearch(filtered) else { return }
          reader.scrollTo(cue, anchor: .top)
        }
        // Lines filled in above, or their translations, would push the current one away. Put it back before that is drawn.
        .onChange(of: ObjectIdentifier(timeline)) { _ in
          if let line = held, line.until <= Date() { hold(reader, line.cue) }
        }
        // Lines that arrived during a glide are made up for once it has ended.
        .task(id: ObjectIdentifier(timeline)) {
          guard let line = held, line.until > Date() else { return }
          try? await Task.sleep(for: .seconds(line.until.timeIntervalSinceNow))
          if !Task.isCancelled { hold(reader, line.cue) }
        }
        .onAppear {
          if following, let nearest { held = (nearest, Date()); reader.scrollTo(nearest, anchor: Self.reading) }
        }
      }
    }
    .animation(.spring(response: 0.36, dampingFraction: 0.86), value: cursor.searching)
    .onChange(of: typing) { active in
      withAnimation(still ? nil : .spring(response: 0.36, dampingFraction: 0.86)) { cursor.typing = active }
    }
    .onDisappear { cursor.typing = false }
    .modifier(CueRegeneration(item: $regenerate))
    .alert("Retranslate this line", isPresented: Binding(
      get: { retranslate != nil }, set: { if !$0 { retranslate = nil } }
    ), presenting: retranslate) { item in
      TextField("Optional instructions", text: $instructions)
      Button(store.requirements(true, false).isEmpty ? AppLanguage.text("Retranslate") : AppLanguage.text("Download and start")) {
        store.infer(true, "auto", style, intent: .line(item.row.cueID, instructions: instructions))
      }.disabled(instructions.utf8.count > 1024 || store.hasActiveTask)
      Button("Cancel", role: .cancel) {}
    } message: { item in
      let missing = store.requirements(true, false)
      if !missing.isEmpty {
        Text(String(format: AppLanguage.text("Download %@ of models to continue."), sizeLabel(missing.reduce(0) { $0 + $1.transferBytes })))
      } else if instructions.utf8.count > 1024 {
        Text(String(format: AppLanguage.text("%@ / 1024 bytes"), String(instructions.utf8.count)))
      } else {
        Text(item.row.text)
      }
    }
    .alert("Clear this translation?", isPresented: Binding(
      get: { clearCue != nil }, set: { if !$0 { clearCue = nil } }
    ), presenting: clearCue) { item in
      Button("Clear", role: .destructive) {
        store.applySubtitle(.clearCue(item.row.cueID))
      }.disabled(store.hasActiveTask)
      Button("Cancel", role: .cancel) {}
    } message: { item in Text(item.row.translation) }
  }

  /// A little below the top, so the lines already heard stay in sight for a moment.
  private static let reading = UnitPoint(x: 0, y: 0.14)

  private func hold(_ reader: ScrollViewProxy, _ cue: Int) {
    guard following, held?.cue == cue, spoken == nil || spoken == cue else { return }
    reader.scrollTo(cue, anchor: Self.reading)
  }

  private func glide(_ reader: ScrollViewProxy, _ cue: Int) {
    held = (cue, Date().addingTimeInterval(still ? 0 : 0.65))
    withAnimation(still ? nil : .timingCurve(0.3, 0, 0.1, 1, duration: 0.62)) { reader.scrollTo(cue, anchor: Self.reading) }
  }

  private var searchField: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("Find subtitles", text: $cursor.query)
        .accessibilityIdentifier("subtitles.search")
        .focused($typing).submitLabel(.search)
      if !cursor.query.isEmpty {
        Button { cursor.query = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
          .accessibilityLabel("Clear").foregroundStyle(.secondary)
      }
    }
    .padding(.leading, 16).frame(minHeight: 46).background(.white.opacity(0.10), in: Capsule())
    .padding(.horizontal, 16).padding(.top, 14)
    .onAppear { if cursor.query.isEmpty { typing = true } }
  }

  private func locate(_ reader: ScrollViewProxy) -> some View {
    Button {
      typing = false
      let quiet = selection.active.isEmpty ? selection.location.map { timeline.rows[$0].startMs + offset } : nil
      cursor.locate()
      guard let nearest else { return }
      Task { @MainActor in
        // Wait for the unfiltered collection before addressing its stable cue ID.
        await Task.yield()
        glide(reader, nearest)
      }
      // Nobody is speaking, so say which line this is.
      if let quiet {
        store.note = String(format: quiet >= store.playbackMs ? AppLanguage.text("Next line · %@") : AppLanguage.text("Last line · %@"),
                            timeLabel(max(0, quiet)))
      }
    } label: {
      Label("Current line", systemImage: "scope").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.night)
        .padding(.horizontal, 18).frame(minHeight: 46).background(.white, in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
    .buttonStyle(PressStyle()).accessibilityIdentifier("subtitles.current").padding(.bottom, 18)
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  @ViewBuilder private func cueStack(_ rows: [SubtitleCue], active: Set<Int>) -> some View {
    let cues = ForEach(rows, id: \.cueID) { row in
      line(row, active: active.contains(row.cueID)).id(row.cueID)
    }
    // A scrolled lazy stack can keep its previous visible range after filtering
    // to a single screen. Materialize short searches so their menus always exist.
    if cursor.searching && rows.count <= 12 {
      VStack(spacing: 2) { cues }.trackCues()
    } else {
      LazyVStack(spacing: 2) { cues }.trackCues()
    }
  }

  private func line(_ row: SubtitleCue, active: Bool) -> some View {
    let start = max(0, row.startMs + offset)
    return CueRow(row: row, start: start, words: row.cueText(dual: timeline.dual), mode: mode, current: active,
                  named: timeline.turns.contains(row.cueID), browsing: cursor.browsing || cursor.searching,
                  options: [store.hasActiveTask, store.playbackDuration > 0]) {
      typing = false
      cursor.browsing = false
      cursor.searching = false
      play(start)
    } actions: { menu(row) }.equatable()
  }

  @ViewBuilder private func menu(_ row: SubtitleCue) -> some View {
      Section {
        Button { edit(row) } label: { Label("Edit subtitle", systemImage: "pencil") }
          .accessibilityIdentifier("subtitles.edit")
        if store.playbackDuration > 0 {
          Button { regenerate = EditItem(row: row) } label: {
            Label("Regenerate this line", systemImage: "waveform")
          }.accessibilityIdentifier("subtitles.regenerateLine")
        }
        Button {
          instructions = ""
          retranslate = EditItem(row: row)
        } label: { Label("Retranslate this line", systemImage: "arrow.triangle.2.circlepath") }
          .accessibilityIdentifier("subtitles.retranslateLine")
        if row.canUndo {
          Button {
            store.applySubtitle(.undoCue(row.cueID))
          } label: { Label("Undo translation change", systemImage: "arrow.uturn.backward") }
            .accessibilityIdentifier("subtitles.undoCue")
        }
      }.disabled(store.hasActiveTask)
      Section {
        Button("Copy original") { UIPasteboard.general.string = row.text }
        if !row.translation.isEmpty {
          Button("Copy translation") { UIPasteboard.general.string = row.translation }
          Button("Clear this translation", role: .destructive) { clearCue = EditItem(row: row) }
            .accessibilityIdentifier("subtitles.clearCue").disabled(store.hasActiveTask)
        }
      }
      if store.hasActiveTask { Text("Stop the current task to edit subtitles.") }
  }
}

private extension View {
  @ViewBuilder func trackCues() -> some View {
    if #available(iOS 17, *) { scrollTargetLayout() } else { self }
  }

  @ViewBuilder func trackCursor(_ position: Binding<Int?>) -> some View {
    if #available(iOS 17, *) { scrollPosition(id: position) } else { self }
  }
}
