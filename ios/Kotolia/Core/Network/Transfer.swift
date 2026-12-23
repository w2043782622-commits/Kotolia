import Foundation

final class Transfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  let destination: URL
  let limit: Int64
  private var requiredRange: String?
  private var reportThrottle = false
  let expected: Int64
  var resume: URL { destination.appendingPathExtension("resume") }
  var failure: Error?
  var saved = false
  private var lastReport = 0.0
  let progress: (Int, Int, Int) -> Void
  private let lock = NSLock()
  private var task: URLSessionDownloadTask?
  private var cancelled = false
  private var callback: CheckedContinuation<URL, Error>?

  init(_ destination: URL, _ expected: Int, _ limit: Int, _ progress: @escaping (Int, Int, Int) -> Void) {
    self.destination = destination
    self.limit = Int64(limit)
    self.expected = Int64(expected)
    self.progress = progress
  }
  func run(_ link: URL, request: URLRequest? = nil, range: String? = nil, lowPriority: Bool = false,
           reportThrottle: Bool = false) async throws -> URL {
    requiredRange = range
    self.reportThrottle = reportThrottle || range != nil
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { callback in
        lock.lock()
        defer { lock.unlock() }
        if cancelled {
          callback.resume(throwing: CancellationError())
          return
        }
        self.callback = callback
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        if let request {
          task = session.downloadTask(with: request)
        } else if let data = try? Data(contentsOf: resume) {
          task = session.downloadTask(withResumeData: data)
          try? FileManager.default.removeItem(at: resume)
        } else {
          task = session.downloadTask(with: link)
        }
        if lowPriority { task?.priority = URLSessionTask.lowPriority }
        task?.resume()
        session.finishTasksAndInvalidate()
      }
    } onCancel: {
      self.lock.lock()
      self.cancelled = true
      self.task?.cancel(byProducingResumeData: { _ in })
      self.lock.unlock()
    }
  }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    let link = try? webURL(request.url?.absoluteString ?? "", relativeTo: response.url)
    completionHandler(link == nil ? nil : request)
  }
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten count: Int64, totalBytesExpectedToWrite total: Int64
  ) {
    if count > limit || (expected > 0 && count > expected) {
      failure = Problem(AppLanguage.text("File size mismatch"))
      downloadTask.cancel()
    } else {
      // Keep exact video byte deltas. Model progress only needs a few UI updates per second.
      let now = ProcessInfo.processInfo.systemUptime
      if expected == 0 || requiredRange != nil || now - lastReport >= 0.1 || count == expected {
        lastReport = now
        progress(Int(bytesWritten), Int(count), max(0, Int(total)))
      }
    }
  }
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    do {
      guard let response = downloadTask.response as? HTTPURLResponse,
        [200, 206].contains(response.statusCode)
      else { throw Problem(AppLanguage.text("Download failed. Check the link.")) }
      if let requiredRange {
        guard response.statusCode == 206, response.value(forHTTPHeaderField: "Content-Range") == requiredRange
        else { throw Problem(AppLanguage.text("The video changed. Download it again.")) }
      }
      let count = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard count > 0, count <= limit, expected == 0 || count == expected else {
        throw Problem(AppLanguage.text("File size mismatch"))
      }
      try? FileManager.default.removeItem(at: destination)
      try FileManager.default.moveItem(at: location, to: destination)
      saved = true
    } catch { failure = error }
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if requiredRange == nil, let data = (error as NSError?)?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
      try? data.write(to: resume, options: .atomic)
    }
    if reportThrottle, let response = task.response as? HTTPURLResponse {
      do { try DownloadThrottle.check(response) } catch { failure = error }
    }
    if let failure = failure ?? error {
      if (failure as NSError).code != NSURLErrorCancelled {
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        Diagnostics.event("transfer.failed", code: status >= 400 ? status : (failure as NSError).code)
      }
      callback?.resume(throwing: failure)
    } else if saved, let url = task.response?.url {
      callback?.resume(returning: url)
    } else {
      callback?.resume(throwing: Problem(AppLanguage.text("Incomplete download")))
    }
    callback = nil
  }
}
