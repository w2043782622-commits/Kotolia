import SwiftUI
import WebKit

struct BrowserVideos: View {
  @ObservedObject var page: BrowserPage
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss

  @State private var artwork: UIImage?
  @State private var selections = [URL: URL]()
  private var activeSource: URL? { page.activeVideo }
  private var canCapture: Bool { !page.info.s("webSource").isEmpty && page.info.n("blocked") == 0 }
  private var subtitles: [Record] { page.info.n("blocked") == 0 ? page.info.list("subtitles") : [] }
  private var previewID: String {
    canCapture && page.info.n("previewReady") == 1 ? page.info.s("webSource") : ""
  }

  private func metadata(_ url: URL) -> Record {
    page.info.list("videos").first { $0.urlKey == url.absoluteString } ?? [:]
  }

  private var others: [URL] {
    page.videos.filter { $0 != activeSource && metadata($0).n("primary") == 1 }
  }

  var body: some View {
    NavigationStack {
      PageList {
        if page.info.n("blocked") == 1 {
          Text("Protected video can only play on this page.").foregroundStyle(.secondary)
        } else if activeSource != nil || canCapture {
          Section {
            videoCard(activeSource, current: true)
          }
        } else if page.videos.isEmpty {
          Text("No video link found. Start playback and try again.").foregroundStyle(.secondary)
        }
        if page.info.n("error") == 1 { Text("The script failed. Using built-in detection.") }
        Section {
          if !others.isEmpty {
            DisclosureGroup {
              ForEach(others, id: \.self) { url in videoCard(url, current: false) }
            } label: {
              resourceLabel("Other videos", icon: "rectangle.stack", count: others.count)
            }
          }
          if !page.videos.isEmpty || !subtitles.isEmpty {
            NavigationLink {
              resources
            } label: {
              resourceLabel("All resources", icon: "tray.full", count: page.videos.count + subtitles.count)
            }.accessibilityIdentifier("browser.allResources")
          }
        }
      }
      .navigationTitle("Web video")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .task { await page.scan() }
      .task(id: previewID) {
        artwork = nil
        guard !previewID.isEmpty,
              let value = try? await page.web.evaluateJavaScript("document[Symbol.for('kotolia.webPlayer')]?.thumbnail?.()") as? String,
              !Task.isCancelled, value.count < 128000, let data = Data(base64Encoded: value) else { return }
        artwork = CoverFiles.thumbnail(data)
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func resourceLabel(_ title: LocalizedStringKey, icon: String, count: Int) -> some View {
    HStack {
      Label(title, systemImage: icon)
      Spacer()
      Text(String(count)).foregroundStyle(.secondary).monospacedDigit()
    }
  }

  private var resources: some View {
    PageList {
      if !subtitles.isEmpty {
        Section("Web subtitles") {
          ForEach(subtitles, id: \.urlKey) { track in
            if let url = try? webURL(track.urlKey) {
              HStack {
                Text([track.s("language"), track.s("format").uppercased(), track.s("title"),
                      url.host ?? "", url.lastPathComponent].filter { !$0.isEmpty }.joined(separator: " · "))
                  .lineLimit(2).font(.subheadline)
                Spacer()
                Button("Copy link") { UIPasteboard.general.url = url }.buttonStyle(.borderless)
              }
            }
          }
        }
      }
      if !page.videos.isEmpty {
        Section("Web video") {
          ForEach(page.videos, id: \.self) { video in sourceRow(video) }
        }
      }
    }.navigationTitle("All resources")
  }

  private func quality(_ url: URL) -> String {
    let label = metadata(url).s("quality")
    return label.isEmpty ? AppLanguage.text("Original source") : label
  }

  private func videoCard(_ source: URL?, current: Bool) -> some View {
    let meta = source.map(metadata) ?? [:]
    let choices = page.videos.filter {
      let item = metadata($0)
      return item.n("group") == meta.n("group") && item.n("alternative") == 1
    }
    let selected = source.flatMap { selections[$0] }.flatMap { choices.contains($0) ? $0 : nil } ?? source
    let duration = current ? page.info.n("duration") : 0
    let fallback = current ? page.web.title : source?.lastPathComponent
    let title = meta.s("title").isEmpty ? fallback ?? AppLanguage.text("Web video") : meta.s("title")
    let details = [selected?.pathExtension.uppercased() ?? "", duration > 0 ? timeLabel(duration) : "",
                   selected?.host ?? page.current.host ?? ""].filter { !$0.isEmpty }
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        if current {
          ZStack {
            Color.accentColor.opacity(0.1)
            if let artwork {
              Image(uiImage: artwork).resizable().scaledToFill()
            } else {
              Image(systemName: "film").foregroundStyle(.tint).font(.title2)
            }
          }
          .frame(width: 104, height: 70).clipShape(RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 3) {
          if current { Text("Current video").font(.caption.weight(.medium)).foregroundStyle(.tint) }
          Text(title).font(.headline).lineLimit(2)
          Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      if let source, let selected {
        if !choices.isEmpty {
          Picker("Video quality", selection: Binding(get: { selected }, set: { selections[source] = $0 })) {
            ForEach([source] + choices, id: \.self) { option in Text(quality(option)).tag(option) }
          }.pickerStyle(.menu)
        }
        actions(selected)
      } else if page.capture == nil {
        Button {
          page.savePlayback(store, recording: false)
          dismiss()
        } label: {
          actionLabel("Download full video", icon: "arrow.down.to.line")
        }.modifier(VideoActionStyle(primary: true))
      }
    }.padding(.vertical, 5)
  }

  private func sourceRow(_ video: URL) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      let prefix = video == activeSource ? AppLanguage.text("Current · ") : ""
      let meta = page.info.list("videos").first { $0.s("url") == video.absoluteString }
      let parts = [meta?.s("quality") ?? "", meta?.s("title") ?? "", video.host ?? "", video.lastPathComponent]
      Text(prefix + parts.filter { !$0.isEmpty }.joined(separator: " · "))
        .lineLimit(2).font(.subheadline).truncationMode(.middle)
      actions(video)
    }.padding(.vertical, 4)
  }

  @ViewBuilder private func videoActions(_ video: URL) -> some View {
    let downloading = store.transfers.contains { $0.source == video }
    Group {
      if video.pathExtension.lowercased() != "flv" {
        Button {
          dismiss()
          page.openVideo(video, play: false)
        } label: {
          actionLabel(downloading ? "Downloading…" : "Download video",
                      icon: downloading ? "arrow.down.circle" : "arrow.down.to.line")
        }
        .modifier(VideoActionStyle(primary: true))
        .disabled(downloading)
      }
      Button { play(video) } label: {
        actionLabel("Open player", icon: "play.fill")
      }.modifier(VideoActionStyle(primary: false))
    }
  }

  private func actionLabel(_ title: LocalizedStringKey, icon: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: icon).imageScale(.small).accessibilityHidden(true)
      Text(title)
    }
    .font(.subheadline.weight(.semibold))
    .frame(maxWidth: .infinity, minHeight: 32)
  }

  private func actions(_ video: URL) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { videoActions(video) }
      VStack(spacing: 8) { videoActions(video) }
    }
  }

  private func play(_ video: URL) {
    dismiss()
    page.openVideo(video, play: true)
  }
}

private struct VideoActionStyle: ViewModifier {
  let primary: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26, *) {
      if primary { content.buttonStyle(.glassProminent) }
      else { content.buttonStyle(.glass).foregroundStyle(.tint) }
    } else {
      if primary { content.buttonStyle(.borderedProminent) }
      else { content.buttonStyle(.bordered) }
    }
  }
}
