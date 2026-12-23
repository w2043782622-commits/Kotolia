import SwiftUI

struct EditItem: Identifiable {
  let row: Record
  let id = UUID()

  func editedRow(text: String, translation: String, speaker: String, start: Int, end: Int) -> Record {
    var updated = row
    let sourceChanged = text != row.s("text")
    let edited = translation != row.s("translation")
    updated["text"] = text
    updated["translation"] = sourceChanged && !edited ? "" : translation
    updated["speaker"] = speaker
    updated["start"] = start
    updated["end"] = end
    if sourceChanged { updated.removeValue(forKey: "lang") }
    if edited { updated["edited"] = 1 }
    return updated
  }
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
    var rows = store.studio.list("rows")
    let old = item.row
    rows.removeAll { $0.n("id") == old.n("id") }
    if !delete {
      guard let a = Int(start), let b = Int(end), a >= 0, b > a,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        problem = AppLanguage.text("Check the timing and original text.")
        return
      }
      if all && !old.s("speaker").isEmpty {
        for i in rows.indices where rows[i].s("speaker") == old.s("speaker") {
          rows[i]["speaker"] = speaker
        }
      }
      rows.append(item.editedRow(text: text, translation: translation, speaker: speaker, start: a, end: b))
    }
    store.update("save", ["rows": rows, "offset": store.studio.n("offset")])
    dismiss()
  }
  var body: some View {
    NavigationStack {
      PageForm {
        Section("Subtitles") {
          TextField("Original", text: $text, axis: .vertical)
          TextField("translation", text: $translation, axis: .vertical)
          if !translation.isEmpty && text != item.row.s("text") && translation == item.row.s("translation") {
            Text("The previous translation will be cleared unless you edit it too.")
              .font(.footnote).foregroundStyle(.secondary)
          }
          TextField("Speaker", text: $speaker)
          if !item.row.s("speaker").isEmpty { Toggle("Rename this speaker throughout", isOn: $all) }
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
        if item.row.n("id") != 0 && store.studio.list("rows").count > 1 {
          Button("Remove line", role: .destructive) { save(true) }
        }
      }.navigationTitle("Edit subtitle").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) { Button("Save as new version") { save(false) } }
        }
        .onAppear {
          text = item.row.s("text")
          translation = item.row.s("translation")
          speaker = item.row.s("speaker")
          start = String(item.row.n("start"))
          end = String(item.row.n("end"))
        }
    }
  }
}
