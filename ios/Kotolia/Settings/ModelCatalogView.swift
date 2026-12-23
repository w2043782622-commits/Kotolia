import SwiftUI

struct ModelLicensesView: View {
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    PageList {
      let notices = store.models.flatMap { $0.list("notices") }
      ForEach(notices.indices, id: \.self) { index in
        let notice = notices[index]
        Section {
          if let source = URL(string: notice.s("url")) {
            Link(destination: source) {
              HStack {
                VStack(alignment: .leading, spacing: 4) {
                  Text(verbatim: notice.s("title")).foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                  Text(verbatim: notice.s("author")).font(.subheadline).foregroundStyle(Color.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(.tint).accessibilityHidden(true)
              }
            }.buttonStyle(.plain)
          }
          let licenses = notice.list("licenses")
          ForEach(licenses.indices, id: \.self) { i in
            if let url = URL(string: licenses[i].s("url")) {
              Link(licenses[i].s("name"), destination: url)
            }
          }
        } footer: {
          if index == notices.indices.last {
            Text("Kotolia uses the ONNX file unchanged. The original model card lists CC BY-SA 4.0 in its metadata and 3.0 in its license notice.")
          }
        }
      }
    }
    .navigationTitle("Third-party licenses")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct ModelCatalogView: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var removing: Record?

  private func selected(_ model: Record) -> Bool {
    !(store.cloudEnabled && model.s("category") == "translation") && store.modelID(model.s("category")) == model.identifier
  }

  var body: some View {
    PageList {
      if let download = store.packDownload {
        Section { SubtitleDownloadStatus(download: download) }
      }
      if !store.models.contains(where: { $0.n("ready") == 1 }) {
        Text("No models downloaded").foregroundStyle(.secondary)
      } else {
        category("asr", title: "Speech recognition")
        category("translation", title: "Translation")
        category("vad", title: "Voice activity detection")
        category("diarization", title: "Overlap detection")
        category("separation", title: "Voice separation")
      }
    }
    .navigationTitle("Downloaded models")
    .navigationBarTitleDisplayMode(.inline)
    .alert(
      AppLanguage.text("Delete downloaded model?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { model in
      Button("Delete", role: .destructive) {
        if SubtitlePreferences.splitsOverlap([model]) { SubtitlePreferences().setSplitOverlap(false) }
        store.change("removeModel", ["id": model.identifier])
      }
      Button("Cancel", role: .cancel) {}
    } message: { model in
      Text(model.s("name") + (selected(model)
        ? "\n" + AppLanguage.text("You’ll need to download this model again to use it. Saved subtitles will stay available.")
        : ""))
    }
  }

  @ViewBuilder
  private func category(_ key: String, title: LocalizedStringKey) -> some View {
    let items = store.models.filter { $0.s("category") == key && $0.n("ready") == 1 }
    if !items.isEmpty {
      Section {
        ForEach(items, id: \.identifier) { model in
          row(model)
        }
      } header: { Text(title) }
    }
  }

  private func row(_ model: Record) -> some View {
    let active = selected(model)
    return HStack {
      VStack(alignment: .leading, spacing: 4) {
        Text(model.s("name")).fixedSize(horizontal: false, vertical: true)
        Text((active ? AppLanguage.text("Selected · ") : AppLanguage.text("Downloaded") + " · ")
             + sizeLabel(model.installationSize))
          .font(.footnote).foregroundStyle(active ? Color.accentColor : .secondary)
      }.padding(.vertical, 4)
      Spacer(minLength: 4)
      Button(role: .destructive) { removing = model } label: {
        Label("Delete", systemImage: "trash").labelStyle(.iconOnly)
          .frame(width: 44, height: 44)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(AppLanguage.text("Delete") + " " + model.s("name"))
      .disabled(store.hasActiveTask || store.packDownload != nil)
    }
  }
}
