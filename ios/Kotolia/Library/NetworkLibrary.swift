import SwiftUI
import UniformTypeIdentifiers

// Files brokers the share and its credentials. Keep a security scope while browsing.
struct ProviderFolder: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @AppStorage(.networkFolder) private var bookmark: String
  @State private var picking = false
  @State private var folder: OriginalVideo?
  @State private var path = [URL]()
  @State private var entries: [Entry]?
  @State private var failed = false

  private struct Entry: Identifiable {
    let id: URL
    let directory: Bool
  }

  var body: some View {
    NavigationStack {
      PageList {
        Section {
          Button("Choose network folder") { picking = true }
          if !path.isEmpty { Button("Parent folder") { path.removeLast() } }
        } footer: {
          Text("Choose an SMB or WebDAV folder in Files. For Synology or QNAP, enable the file provider first.")
        }
        if failed { Text("Cannot open this folder. Check the connection or select it again.") }
        else if let entries {
          if entries.isEmpty { Text("No videos in this folder") }
          ForEach(entries) { entry in
            Button {
              if entry.directory { path.append(entry.id) }
              else { store.importVideo(entry.id); dismiss() }
            } label: {
              Label(entry.id.lastPathComponent, systemImage: entry.directory ? "folder" : "film")
            }
          }
        } else if !bookmark.isEmpty { ProgressView() }
      }
      .navigationTitle("Network storage (NAS)").navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Close") { dismiss() } }
      .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
        guard case let .success(url) = result else { return }
        let picked = OriginalVideo(url)
        Task {
          do {
            bookmark = try await Task.detached { try picked.bookmark() }.value
            path = []
            folder = picked
          } catch { failed = true }
        }
      }
      .task(id: path.last ?? folder?.url) {
        guard !bookmark.isEmpty else { return }
        entries = nil
        failed = false
        do {
          let handle = bookmark
          if folder == nil {
            folder = try await Task.detached { try OriginalVideo.resolve(handle).video }.value
            return
          }
          guard let directory = path.last ?? folder?.url else { return }
          let list = try await Task.detached {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentTypeKey, .isSymbolicLinkKey]
            let files = try FileManager.default.contentsOfDirectory(at: directory,
              includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            return files.compactMap { url -> Entry? in
              guard let info = try? url.resourceValues(forKeys: keys), info.isSymbolicLink != true else { return nil }
              let child = info.isDirectory == true
              guard child || info.contentType?.conforms(to: .movie) == true ||
                ["mkv", "webm", "mp4", "m4v", "mov"].contains(url.pathExtension.lowercased()) else { return nil }
              return Entry(id: url, directory: child)
            }.sorted {
              if $0.directory != $1.directory { return $0.directory }
              return $0.id.lastPathComponent.localizedStandardCompare($1.id.lastPathComponent) == .orderedAscending
            }
          }.value
          if !Task.isCancelled { entries = list }
        } catch { if !Task.isCancelled { failed = true } }
      }
    }
  }
}
