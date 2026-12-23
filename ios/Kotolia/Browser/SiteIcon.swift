import CryptoKit
import Foundation
import WebKit

enum SiteIcons {
  private static func path(_ url: URL) -> URL? {
    guard let host = url.host?.lowercased(), let scheme = url.scheme, ["http","https"].contains(scheme),
          let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
    let origin = "\(scheme)://\(host):\(url.port ?? -1)"
    let key = SHA256.hash(data: Data(origin.utf8)).map { String(format: "%02x", $0) }.joined()
    return root.appendingPathComponent("site-icons").appendingPathComponent(key)
  }

  static func read(_ url: URL) async -> Data? {
    await Task.detached(priority: .utility) { path(url).flatMap { try? Data(contentsOf: $0) } }.value
  }

  // Read public icon declarations in an isolated world. Do not send page
  // addresses to an external favicon lookup service.
  @MainActor static func capture(_ web: WKWebView, _ url: URL) async {
    let script = """
      const urls = [...document.querySelectorAll('link[rel~="apple-touch-icon"],link[rel~="icon"]')]
        .map(link => link.href).slice(0, 3);
      urls.push(new URL('/favicon.ico',location.origin).href);
      for (const href of new Set(urls)) {
        try {
          const u = new URL(href);
          if (u.origin !== location.origin || u.username || u.password) continue;
          const img = new Image();
          img.referrerPolicy = 'no-referrer';
          img.src = href;
          await Promise.race([img.decode(),new Promise((_,reject)=>setTimeout(reject,1800))]);
          const canvas = document.createElement('canvas');
          canvas.width = canvas.height = 64;
          canvas.getContext('2d').drawImage(img,0,0,64,64);
          return canvas.toDataURL().split(',')[1];
        } catch (_) {}
      }
      return '';
      """
    guard web.url == url, let encoded = try? await web.callAsyncJavaScript(
      script, arguments: [:], in: nil, contentWorld: .defaultClient) as? String,
      web.url == url, !encoded.isEmpty, encoded.count < 65536,
      let data = Data(base64Encoded: encoded) else { return }
    await Task.detached(priority: .utility) {
      guard let file = path(url) else { return }
      let folder = file.deletingLastPathComponent()
      let fm = FileManager.default
      try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
      try? data.write(to: file, options: .atomic)
      let entries = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
      if entries.count > 256 {
        func date(_ entry: URL) -> Date {
          (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        for entry in entries.sorted(by: { date($0) < date($1) }).prefix(entries.count - 256) {
          try? fm.removeItem(at: entry)
        }
      }
    }.value
  }
}
