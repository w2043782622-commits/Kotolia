import Foundation
import Network

/// One long page on a random loopback port. No external requests or browsing history.
final class LoopbackPage {
  private let listener: NWListener
  private let queue = DispatchQueue(label: "kotolia.tests.loopback")

  init() throws {
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    listener = try NWListener(using: params)
  }

  func start(centerMarker: Bool = false) async throws -> String {
    let body = """
      <!doctype html><meta name="viewport" content="width=device-width">
      <title>Field notes</title>
      <style>body{font:20px system-ui;color:#153546;background:#deeef3;margin:4em 1em}
      \(centerMarker ? "button{display:block;margin-left:120px}video{display:block;background:#18324b}" : "")
      section{height:72vh;padding:30px;border-top:1px solid #70919d}</style>
      <h1>Field notes</h1>
      <div class="ad-overlay">Advertisement</div>
      <button data-skip-ad onclick="this.textContent='Skipped';this.disabled=true">Skip ad</button>
      <video preload="none" data-source="/sample.mp4">
        <track kind="subtitles" srclang="ja" label="Fixture captions" src="/fixture.vtt">
      </video>
      \((1...12).map { "<section>Ferry stop \($0)</section>" }.joined())
      """
    let response = Data(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n" +
                         "Connection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n" + body).utf8)
    listener.newConnectionHandler = { [queue] connection in
      connection.start(queue: queue)
      connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
        let request = String(decoding: data ?? Data(), as: UTF8.self)
        let vtt = "WEBVTT\n\n00:00.000 --> 00:15.000\nKotolia source cue\n"
        let resource = Data(("HTTP/1.1 200 OK\r\nContent-Type: text/vtt\r\nConnection: close\r\n" +
                             "Content-Length: \(vtt.utf8.count)\r\n\r\n" + vtt).utf8)
        connection.send(content: request.hasPrefix("GET /fixture.vtt ") ? resource : response, completion: .contentProcessed { _ in connection.cancel() })
      }
    }
    listener.start(queue: queue)
    for _ in 0 ..< 100 {
      if case .ready = listener.state, let port = listener.port, port.rawValue > 0 {
        return "http://127.0.0.1:\(port.rawValue)/"
      }
      if case .failed(let error) = listener.state { throw error }
      try await Task.sleep(nanoseconds: 25_000_000)
    }
    throw URLError(.cannotConnectToHost)
  }

  func stop() { listener.cancel() }
}
