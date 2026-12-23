import SwiftUI

struct EditItem: Identifiable {
  let row: SubtitleCue
  let id = UUID()
}

struct EditorView: View {
  let item: EditItem
  @EnvironmentObject var store: LibraryStore
  @Environment(\.dismiss) var dismiss
  @State private var text = ""
  @State private var translation = ""
  @State private var speaker = ""
  @State private var start = ""
  @State private var end = ""
  @State private var all = false
  @State private var problem = ""
  func save(_ delete: Bool) {
    var rows = store.timeline.rows
    let old = item.row
    rows.removeAll { $0.cueID == old.cueID }
    if !delete {
      guard let a = Int(start), let b = Int(end), a >= 0, b > a,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        problem = AppLanguage.text("Check the timing and original text.")
        return
      }
      if all && !old.speaker.isEmpty {
        for i in rows.indices where rows[i].speaker == old.speaker {
          rows[i] = rows[i].renamed(speaker)
        }
      }
      rows.append(old.editedRow(text: text, translation: translation, speaker: speaker, start: a, end: b))
    }
    store.applySubtitle(.save(rows: rows, offset: store.subtitleSnapshot.offsetMs))
    dismiss()
  }
  var body: some View {
    NavigationStack {
      PageForm {
        Section("Subtitles") {
          TextField("Original", text: $text, axis: .vertical)
          TextField("translation", text: $translation, axis: .vertical)
          if !translation.isEmpty && text != item.row.text && translation == item.row.translation {
            Text("The previous translation will be cleared unless you edit it too.")
              .font(.footnote).foregroundStyle(.secondary)
          }
          TextField("Speaker", text: $speaker)
          if !item.row.speaker.isEmpty { Toggle("Rename this speaker throughout", isOn: $all) }
        }
        Section("Time (milliseconds)") {
          LabeledContent("Start") {
            TextField("Start", text: $start).keyboardType(.numberPad).multilineTextAlignment(.trailing)
          }
          LabeledContent("End") {
            TextField("End", text: $end).keyboardType(.numberPad).multilineTextAlignment(.trailing)
          }
        }
        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        if item.row.cueID != 0 && store.timeline.rows.count > 1 {
          Button("Remove line", role: .destructive) { save(true) }
        }
      }.navigationTitle("Edit subtitle").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) { Button("Save as new version") { save(false) } }
        }
        .onAppear {
          text = item.row.text
          translation = item.row.translation
          speaker = item.row.speaker
          start = String(item.row.startMs)
          end = String(item.row.endMs)
        }
    }
  }
}
