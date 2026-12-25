import Foundation

// 只共享传输层。授权头始终随单次请求发送，代理不同的请求不会共用连接。
actor RequestSessions {
  static let shared = RequestSessions()
  private final class Entry {
    let proxy: String
    let transfer: Bool
    let session: URLSession
    init(proxy: String, transfer: Bool) throws {
      self.proxy = proxy
      self.transfer = transfer
      let config = try API.configuration(proxy)
      if transfer { config.timeoutIntervalForResource = 3600 }
      session = URLSession(configuration: config)
    }
    deinit { session.finishTasksAndInvalidate() }
  }
  private var recent: [Entry] = []

  private func acquire(_ proxy: String, transfer: Bool) throws -> Entry {
    let item: Entry
    if let index = recent.firstIndex(where: { $0.proxy == proxy && $0.transfer == transfer }) {
      item = recent.remove(at: index)
    } else {
      item = try Entry(proxy: proxy, transfer: transfer)
      if recent.count == 4 { recent.removeFirst() }
    }
    recent.append(item)
    return item
  }

  func data(_ request: URLRequest, proxy: String, transfer: Bool = false) async throws -> (
    Data, URLResponse
  ) {
    try Task.checkCancellation()
    let entry = try acquire(proxy, transfer: transfer)
    // 切到后台或淘汰旧连接时，正在提交的请求仍持有会话。
    defer { withExtendedLifetime(entry) {} }
    return try await entry.session.data(for: request, delegate: NoRedirect.shared)
  }

  func download(_ request: URLRequest, proxy: String) async throws -> (URL, URLResponse) {
    try Task.checkCancellation()
    let entry = try acquire(proxy, transfer: true)
    defer { withExtendedLifetime(entry) {} }
    return try await entry.session.download(for: request, delegate: NoRedirect.shared)
  }

  func clear() { recent.removeAll() }
}
