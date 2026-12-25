import Foundation
import Network

struct AppProxy: Codable, Equatable, Sendable {
  enum Kind: String, Codable, CaseIterable, Sendable {
    case http = "HTTP"
    case socks5 = "SOCKS5"
  }
  var enabled = false
  var kind: Kind = .http
  var host = ""
  var port = ""

  var address: String {
    let server = host.trimmed.contains(":") ? "[\(host.trimmed)]" : host.trimmed
    return "\(kind.rawValue.lowercased())://\(server):\(port.trimmed)"
  }

  static func validHost(_ host: String) -> Bool {
    if host.contains(":") { return IPv6Address(host) != nil }
    return !host.isEmpty && host.utf8.count <= 253
      && host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
        $0.range(of: "^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$", options: .regularExpression)
          != nil
      }
  }

  func validate() throws {
    guard Self.validHost(host.trimmed) else {
      throw DeckError("请输入主机名或 IP，不含协议和端口", "Enter a hostname or IP without the scheme or port")
    }
    guard let number = UInt16(port.trimmed), number > 0, port.trimmed.allSatisfy(\.isNumber) else {
      throw DeckError("端口范围为 1–65535", "Use a port from 1 to 65535")
    }
    _ = try API.configuration(address)
  }

  func check() async throws {
    try validate()
    let config = try API.configuration(address)
    config.timeoutIntervalForResource = 12
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    // 验证 HTTPS 隧道时仅访问无鉴权的公开地址，不附带账户密钥。
    let url = URL(string: "https://api.cloudflare.com/client/v4/ips")!
    let (data, response) = try await session.data(from: url, delegate: NoRedirect.shared)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      try JSON(data: data)["success"] == .bool(true)
    else {
      throw DeckError(
        "代理未能连接 Cloudflare API", "Could not reach the Cloudflare API through this proxy")
    }
  }
}
