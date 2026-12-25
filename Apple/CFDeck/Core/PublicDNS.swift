import Foundation

struct PublicDNS: Decodable, Sendable {
  struct Entry: Decodable, Hashable {
    let name: String
    let type: Int
    let TTL: Int
    let data: String
    var label: String {
      PublicDNS.types.first { $0.value == type }?.key ?? "TYPE\(type)"
    }
  }
  let Status: Int
  let AD: Bool?
  let Answer: [Entry]?
  static let types = [
    "A": 1, "NS": 2, "CNAME": 5, "PTR": 12, "MX": 15, "TXT": 16,
    "AAAA": 28, "SRV": 33, "SVCB": 64, "HTTPS": 65, "CAA": 257,
  ]

  func hasAnswer(for type: String) -> Bool {
    Status == 0 && Answer?.contains { $0.type == Self.types[type] } == true
  }

  static func request(name: String, type: String) throws -> URLRequest {
    let owner = name.trimmed.lowercased()
    guard types[type] != nil, !owner.contains("*"), owner.contains("."),
      try DNSRules.owner(owner, zone: owner) == owner,
      var url = URLComponents(string: "https://cloudflare-dns.com/dns-query")
    else { throw DeckError("请填写具体域名", "Enter a fully qualified hostname") }
    url.queryItems = [
      URLQueryItem(name: "name", value: owner), URLQueryItem(name: "type", value: type),
    ]
    guard let target = url.url else { throw DeckError.unexpected }
    // 公共解析服务不能收到 Cloudflare 账户凭据。
    var request = URLRequest(url: target, timeoutInterval: 8)
    request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
    return request
  }

  static func lookup(name: String, type: String, proxy: String) async throws -> Self {
    let query = try request(name: name, type: type)
    #if DEBUG && !SWIFT_PACKAGE
      if ProcessInfo.processInfo.arguments.contains("-UITesting") {
        return Self(
          Status: 0, AD: false, Answer: [.init(name: name, type: 1, TTL: 120, data: "192.0.2.16")])
      }
    #endif
    let config = try API.configuration(proxy)
    config.timeoutIntervalForResource = 12
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: query, delegate: NoRedirect.shared)
    guard let http = response as? HTTPURLResponse else { throw DeckError.unexpected }
    guard http.statusCode == 200 else {
      throw DeckError(
        "解析查询失败 · HTTP \(http.statusCode)", "DNS lookup failed · HTTP \(http.statusCode)")
    }
    return try JSONDecoder().decode(Self.self, from: data)
  }
}
