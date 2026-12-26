import Foundation
import Network

struct Zone: Identifiable, Codable, Hashable, Sendable {
  let id, name: String
  let status: String?
}

enum Product: String, CaseIterable, Codable, Identifiable, Sendable {
  case domains = "DNS · SSL/TLS"
  case registrar = "Registrar"
  case redirects = "Bulk Redirects"
  case tunnel = "Tunnel"
  case access = "Access"
  case r2 = "R2"
  case email = "Email Routing"
  case workers = "Workers"
  case pages = "Pages"
  case gateway = "AI Gateway"
  case inference = "Workers AI"
  case accountTokens = "Account API Tokens"
  case userTokens = "User API Tokens"
  var id: String { rawValue }
}

struct Token: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var label = ""
  var secret = ""
  var writes = false
  var products = Set<Product>()
  var isDefault = true
  var allFeatures = true
  func covers(_ product: Product) -> Bool {
    (isDefault && allFeatures) || products.contains(product)
  }
}

enum Integration: String, Identifiable, Codable, CaseIterable, Sendable {
  case r2 = "R2 S3"
  case tailscale = "Tailscale"
  case headscale = "Headscale"
  case pangolin = "Pangolin"
  case resend = "Resend"
  var id: String { rawValue }
}

struct Connection: Codable, Equatable, Sendable {
  var secret = ""
  var resource = ""
  var origin = ""
  var accessKey = ""
  var observe = ""
  var schedule = ""
  var writes = false
}

struct Account: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var label = ""
  var accountID = ""
  var tokens = [Token]()
  var connections = [Integration: Connection]()
  var proxy = ""
  // 仅运行时注入，编辑账户时不能把应用代理写回单个账户。
  var applicationProxy: String?
  var writeAccess: [WriteTarget: WriteAccess] = [:]
  var effectiveProxy: String { applicationProxy ?? proxy }
  private enum CodingKeys: String, CodingKey {
    case id, label, accountID, tokens, connections, proxy
  }

  func token(for product: Product) -> Token? {
    tokens.first { !$0.isDefault && $0.covers(product) }
      ?? tokens.first { $0.isDefault && $0.covers(product) }
  }

  func api(_ product: Product) -> API? {
    guard let key = token(for: product) else { return nil }
    return API(
      accountID: accountID, secret: key.secret, allowWrites: key.writes, proxy: effectiveProxy,
      permission: writeAccess[.token(key.id)])
  }

  func integration(_ kind: Integration) -> API? {
    guard let c = connections[kind] else { return nil }
    let base: String
    switch kind {
    case .r2: return nil
    case .tailscale: base = "https://api.tailscale.com/api/v2"
    case .headscale: base = c.origin + "/api/v1"
    case .pangolin: base = c.origin + "/v1"
    case .resend: base = "https://api.resend.com"
    }
    return API(
      accountID: accountID, secret: c.secret, allowWrites: c.writes, proxy: effectiveProxy, base: base,
      connection: c, permission: writeAccess[.connection(kind)])
  }

  func validate() throws {
    guard !label.trimmed.isEmpty,
      accountID.range(of: #"^[a-fA-F0-9]{32}$"#, options: .regularExpression) != nil
    else { throw DeckError("请输入名称和 32 位账户 ID", "Enter a name and a 32-digit account ID") }
    guard Set(tokens.map(\.id)).count == tokens.count else { throw DeckError.conflict }
    var used = Set<Product>()
    guard tokens.filter(\.isDefault).count <= 1 else {
      throw DeckError("只能设置一个默认 Token", "Choose one default token")
    }
    for key in tokens {
      guard !key.secret.trimmed.isEmpty, !key.secret.contains(where: \.isWhitespace),
        (key.isDefault && key.allFeatures) || !key.products.isEmpty
      else {
        throw DeckError("请输入 Token 并选择功能", "Enter a token and select its features")
      }
      if !key.isDefault {
        guard used.isDisjoint(with: key.products) else {
          throw DeckError("同一功能只能指定一个专用 Token", "A feature can only have one dedicated token")
        }
        used.formUnion(key.products)
      }
    }
    for (kind, config) in connections {
      if [.headscale, .pangolin].contains(kind) || (kind == .r2 && !config.origin.isEmpty) {
        guard API.isOrigin(config.origin) else {
          throw DeckError("请填写有效的 HTTPS 源地址", "Enter an HTTPS origin without a path")
        }
      }
      if config.secret.isEmpty
        && !(kind == .resend && (!config.observe.isEmpty || !config.schedule.isEmpty))
      {
        throw DeckError("请填写密钥", "Enter a key")
      }
      guard
        (kind != .r2 || !config.accessKey.isEmpty)
          && (kind != .pangolin || !config.resource.isEmpty)
      else {
        throw DeckError("缺少凭证标识或组织 ID", "Enter the access key ID or organization ID")
      }
    }
    _ = try API.configuration(proxy)
  }
}

struct Workspace: Codable, Equatable, Sendable {
  var accounts = [Account]()
  var selected: UUID?
  var importedFrom: String?
  var appProxy: AppProxy?
  var syncProfile: SyncProfile?
  var active: Account? { (accounts.first { $0.id == selected } ?? accounts.first).map(routed) }

  func routed(_ source: Account) -> Account {
    var account = source
    account.applicationProxy = appProxy?.enabled == true ? appProxy?.address : nil
    return account
  }
}

struct DeckError: LocalizedError, Sendable {
  let zh, en: String
  let status: Int?
  init(_ zh: String, _ en: String, status: Int? = nil) {
    self.zh = zh
    self.en = en
    self.status = status
  }
  var errorDescription: String? {
    UserDefaults.standard.string(forKey: "language") == "en" ? en : zh
  }
  static let unexpected = DeckError("响应格式异常，请刷新", "Unexpected response. Refresh and try again.")
  static let conflict = DeckError("资源已更改，请刷新后再操作", "This resource changed. Refresh before editing.")
  static let denied = DeckError(
    "此凭证只读，请先在账户设置中允许修改", "Read-only credential. Enable changes in account settings.")
}

extension String {
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var segment: String {
    addingPercentEncoding(
      withAllowedCharacters: CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
  }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
  static let shared = NoRedirect()
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

struct API: Sendable {
  let accountID, secret: String
  private let initialWrites: Bool
  let permission: WriteAccess?
  var allowWrites: Bool { permission?.enabled ?? initialWrites }

  init(
    accountID: String, secret: String, allowWrites: Bool, proxy: String = "",
    base: String = "https://api.cloudflare.com/client/v4", connection: Connection? = nil,
    permission: WriteAccess? = nil
  ) {
    self.accountID = accountID
    self.secret = secret
    initialWrites = allowWrites
    self.proxy = proxy
    self.base = base
    self.connection = connection
    self.permission = permission
  }
  var proxy = ""
  var base = "https://api.cloudflare.com/client/v4"
  var connection: Connection?
  #if SWIFT_PACKAGE
    var testReply: (@Sendable (URLRequest) async throws -> (Data, Int))?
  #endif
  var root: String { "/accounts/\(accountID)" }

  static func isOrigin(_ value: String) -> Bool {
    guard let u = URLComponents(string: value) else { return false }
    return u.scheme == "https" && u.host?.isEmpty == false && u.user == nil && u.password == nil
      && u.query == nil && u.fragment == nil && u.path.isEmpty
  }

  static func configuration(_ proxy: String) throws -> URLSessionConfiguration {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 30
    config.timeoutIntervalForResource = 90
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    if !proxy.isEmpty {
      guard let u = URLComponents(string: proxy), let host = u.host, !host.isEmpty,
        let port = u.port, (1...65535).contains(port), let scheme = u.scheme,
        ["http", "socks5"].contains(scheme),
        u.user == nil, u.password == nil, u.path.isEmpty, u.query == nil, u.fragment == nil
      else {
        throw DeckError(
          "代理格式应为 http://主机:端口 或 socks5://主机:端口", "Use http://host:port or socks5://host:port")
      }
      let plainHost = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
      guard let number = NWEndpoint.Port(rawValue: UInt16(port)), AppProxy.validHost(plainHost) else {
        throw DeckError("请检查代理主机和端口", "Check the proxy host and port")
      }
      let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(plainHost), port: number)
      var route = scheme == "socks5" ? ProxyConfiguration(socksv5Proxy: endpoint)
        : ProxyConfiguration(httpCONNECTProxy: endpoint)
      route.allowFailover = false
      config.proxyConfigurations = [route]
    }
    return config
  }

  func build(
    _ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil,
    contentType: String = "application/json", purpose: String = "", analytics: Bool = false
  ) throws -> URLRequest {
    // 可用性查询使用 POST 传递域名清单，仅对当前账户的精确路径放行。
    let domainCheck = connection == nil && method == "POST" && path == root + "/registrar/domain-check"
    guard method == "GET" || allowWrites || domainCheck
      || (analytics && method == "POST" && path == "/graphql")
    else { throw DeckError.denied }
    guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("?"), !path.contains("#"),
      !path.split(separator: "/").contains(where: {
        ["..", "."].contains(String($0).removingPercentEncoding ?? "")
      }),
      var parts = URLComponents(string: base + path), parts.scheme == "https", parts.host != nil,
      parts.user == nil
    else { throw DeckError.unexpected }
    var params = query
    if method == "GET" && connection == nil && path == "/zones" { params["account.id"] = accountID }
    if !params.isEmpty {
      parts.queryItems = params.sorted(by: { $0.key < $1.key }).map {
        URLQueryItem(name: $0.key, value: $0.value)
      }
    }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    guard let url = parts.url else { throw DeckError.unexpected }
    var credential = secret
    if let c = connection, base == "https://api.resend.com" {
      if purpose == "observe" { credential = c.observe.isEmpty ? c.schedule : c.observe }
      if purpose == "schedule" { credential = c.schedule }
    }
    guard !credential.isEmpty, credential.rangeOfCharacter(from: .newlines) == nil else {
      throw DeckError("请先配置对应的 API 密钥", "Configure a key for this action first")
    }
    var req = URLRequest(url: url)
    req.httpMethod = method
    req.httpBody = body
    if body != nil { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
    req.setValue("Bearer " + credential, forHTTPHeaderField: "Authorization")
    req.setValue("CFDeck/0.1.2", forHTTPHeaderField: "User-Agent")
    return req
  }

  func request(
    _ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil,
    contentType: String = "application/json", purpose: String = ""
  ) async throws -> Data {
    try await send(
      build(method, path, query: query, body: body, contentType: contentType, purpose: purpose))
  }

  func send(_ req: URLRequest) async throws -> Data {
    let analytics = connection == nil && req.url?.lastPathComponent == "graphql"
    #if SWIFT_PACKAGE
      if let testReply {
        let (data, status) = try await testReply(req)
        return try validate(data, status: status, analytics: analytics)
      }
    #elseif DEBUG
      if ProcessInfo.processInfo.arguments.contains("-UITesting") {
        return try await TestTransport.shared.reply(req, accountID: accountID)
      }
    #endif
    let (data, response) = try await RequestSessions.shared.data(req, proxy: proxy)
    guard let http = response as? HTTPURLResponse else { throw DeckError.unexpected }
    return try validate(data, status: http.statusCode, analytics: analytics)
  }

  func validate(_ data: Data, status: Int, analytics: Bool = false) throws -> Data {
    // 只检查响应头字段，成功时不再额外构造整棵 Foundation 对象树。
    struct Envelope: Decodable {
      struct Failure: Decodable {}
      let success: Bool?
      let errors: [Failure]?
    }
    if (200...299).contains(status), let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
      envelope.success != false, connection != nil || envelope.errors?.isEmpty != false {
      return data
    }
    let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let errors = object?["errors"] as? [[String: Any]]
    if !(200...299).contains(status) || object?["success"] as? Bool == false
      || (connection == nil && errors?.isEmpty == false)
    {
      let code = (errors?.first?["code"] as? NSNumber)?.stringValue ?? String(status)
      let msg = (errors?.first?["message"] ?? object?["message"]) as? String
      var detail = msg ?? HTTPURLResponse.localizedString(forStatusCode: status)
      let credentials = [
        secret, connection?.secret, connection?.observe, connection?.schedule,
        connection?.accessKey,
      ]
      for key in credentials.compactMap({ $0 }).sorted(by: { $0.count > $1.count })
      where !key.isEmpty {
        detail = detail.replacingOccurrences(of: key, with: "•••")
      }
      detail = String(detail.prefix(200))
      if analytics && (status == 200 || status == 403) {
        if detail.localizedCaseInsensitiveContains("does not have access to the path") {
          throw DeckError(
            "当前账户无法访问此统计数据集，请检查套餐和数据访问范围",
            "This dataset is unavailable. Check the account plan and dataset access.",
            status: status)
        }
        if status == 200 {
          throw DeckError(
            "统计查询失败 · \(detail)", "Analytics query failed · \(detail)", status: status)
        }
      }
      switch status {
      case 401:
        throw DeckError(
          "服务端验证失败（HTTP 401 · \(code)），请检查凭证是否有效",
          "Authentication failed (HTTP 401 · \(code)). Check your credentials.", status: status)
      case 403:
        throw DeckError(
          "服务端授权失败（HTTP 403 · \(code)），请检查云端权限和资源范围",
          "Server denied access (HTTP 403 · \(code)). Check provider permissions and scope.", status: status)
      case 429: throw DeckError("请求过于频繁，请稍后重试", "Rate limit reached. Retry later.", status: status)
      default: throw DeckError("\(code) · \(detail)", "\(code) · \(detail)", status: status)
      }
    }
    return data
  }

  @discardableResult
  func verify() async throws -> String {
    let result: Data
    do { result = try await request("GET", "/user/tokens/verify") } catch let error as DeckError
      where [400, 401, 403, 404].contains(error.status ?? 0)
    {
      result = try await request("GET", root + "/tokens/verify")
    }
    let token = try JSON(data: result)["result"]
    guard token["status"].string == "active" else {
      throw DeckError("Token 未激活，请检查有效期", "Token inactive. Check its expiration.")
    }
    return token["id"].string
  }
}
