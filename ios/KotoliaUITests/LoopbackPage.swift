import Foundation
import Network
import UIKit

/// One long page on a random loopback port. No external requests or browsing history.
final class LoopbackPage {
  private let listener: NWListener
  private let queue = DispatchQueue(label: "kotolia.tests.loopback")

  init() throws {
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    listener = try NWListener(using: params)
  }

  func start(centerMarker: Bool = false, movie: Data? = nil, withHistory: Bool = false) async throws -> String {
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
    func html(_ content: String) -> Data {
      Data(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n" +
            "Connection: close\r\nContent-Length: \(content.utf8.count)\r\n\r\n" + content).utf8)
    }
    let response = html(body)
    let index = html("""
      <!doctype html><meta name="viewport" content="width=device-width">
      <title>Trip log</title><body style="font:20px system-ui;margin:5em 1em">
      <h1>Trip log</h1><a href="/notes">Read the notes</a>
      """)
    listener.newConnectionHandler = { [queue] connection in
      connection.start(queue: queue)
      connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
        let request = String(decoding: data ?? Data(), as: UTF8.self)
        if let movie {
          let data = Self.mediaResponse(request, movie)
          connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
          return
        }
        if withHistory && request.hasPrefix("GET / ") {
          connection.send(content: index, completion: .contentProcessed { _ in connection.cancel() })
          return
        }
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

  private static func mediaResponse(_ request: String, _ movie: Data) -> Data {
    func send(_ status: String, _ body: Data, headers: String = "") -> Data {
      Data("HTTP/1.1 \(status)\r\nConnection: close\r\n\(headers)Content-Length: \(body.count)\r\n\r\n".utf8) + body
    }
    func json(_ text: String) -> Data {
      send("200 OK", Data(text.utf8), headers: "Content-Type: application/json\r\n")
    }
    if request.hasPrefix("POST /Users/AuthenticateByName ") {
      return json(#"{"AccessToken":"fixture-token","User":{"Id":"fixture-user"}}"#)
    }
    if request.hasPrefix("GET /Users/fixture-user/Views ") {
      return json(#"{"Items":[{"Id":"collection","Name":"Cinema","IsFolder":true}],"TotalRecordCount":1}"#)
    }
    if request.hasPrefix("GET /Users/fixture-user/Items?") {
      return json("""
        {"Items":[{"Id":"fixture","Name":"Northern Light","MediaType":"Video","Type":"Movie",
         "Overview":"A journey across the Arctic.","ProductionYear":2026,"Container":"mp4",
         "RunTimeTicks":600000000,"ImageTags":{"Primary":"poster"}}],"TotalRecordCount":1}
        """)
    }
    if request.hasPrefix("GET /Items/fixture/Images/Primary?") {
      let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 180)).pngData { renderer in
        let context = renderer.cgContext
        context.setFillColor(UIColor(red: 0.04, green: 0.12, blue: 0.26, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 180))
        context.setFillColor(UIColor.systemMint.cgColor)
        context.fillEllipse(in: CGRect(x: 22, y: 35, width: 76, height: 76))
        context.setFillColor(UIColor.systemIndigo.cgColor)
        context.addLines(between: [CGPoint(x: 0, y: 115), CGPoint(x: 46, y: 70), CGPoint(x: 120, y: 115)])
        context.fillPath()
        ("NORTHERN LIGHT" as NSString).draw(at: CGPoint(x: 11, y: 136),
          withAttributes: [.foregroundColor: UIColor.white, .font: UIFont.boldSystemFont(ofSize: 11)])
      }
      return send("200 OK", image, headers: "Content-Type: image/png\r\n")
    }
    if request.hasPrefix("PROPFIND / ") {
      let xml = """
        <multistatus xmlns="DAV:"><response><href>/Sample.mp4</href>
        <propstat><prop><resourcetype/></prop><status>HTTP/1.1 200 OK</status></propstat>
        </response></multistatus>
        """
      return send("207 Multi-Status", Data(xml.utf8), headers: "Content-Type: application/xml\r\n")
    }
    guard request.hasPrefix("GET /Sample.mp4 ") || request.hasPrefix("GET /Videos/fixture/stream?static=true "),
          let range = request.lowercased().components(separatedBy: "\r\n").first(where: { $0.hasPrefix("range: bytes=") })
    else { return send("400 Bad Request", Data()) }
    let bounds = range.dropFirst(13).split(separator: "-").compactMap { Int($0) }
    guard bounds.count == 2, bounds[0] >= 0, bounds[1] >= bounds[0], bounds[1] < movie.count
    else { return send("416 Range Not Satisfiable", Data()) }
    return send("206 Partial Content", movie.subdata(in: bounds[0]..<(bounds[1]+1)),
                headers: "Content-Range: bytes \(bounds[0])-\(bounds[1])/\(movie.count)\r\nETag: \"fixture\"\r\n")
  }

  func stop() { listener.cancel() }
}
