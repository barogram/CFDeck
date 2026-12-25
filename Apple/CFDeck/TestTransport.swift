#if DEBUG
  import Foundation

  // UI 自动化进程只访问内存里的数据。未匹配的路径直接失败，避免回落到网络。
  actor TestTransport {
    static let shared = TestTransport()
    private var record: JSON = [
      "id": "entry", "type": "A", "name": "blog.example.org", "content": "192.0.2.16",
      "ttl": .number(1), "proxied": .bool(false), "proxiable": .bool(true),
    ]
    func reply(_ request: URLRequest, accountID: String) throws -> Data {
      guard let url = request.url else { throw DeckError.unexpected }
      let path = url.path
      let zone: JSON = [
        "id": "site", "name": "example.org", "status": "active",
        "account": ["id": .string(accountID)],
      ]
      let response: JSON
      switch (request.httpMethod, path) {
      case ("GET", "/client/v4/user/tokens/verify"): response = ["status": "active"]
      case ("GET", _) where path.hasSuffix("/tokens"): response = []
      case ("GET", _) where path.hasSuffix("/tokens/permission_groups"):
        response = [
          [
            "id": "pages-read", "name": "Pages Read", "is_selectable": .bool(true),
            "scopes": ["com.cloudflare.api.account"],
          ]
        ]
      case ("GET", "/client/v4/zones"): response = [zone]
      case ("GET", "/client/v4/zones/site"): response = zone
      case ("GET", "/client/v4/zones/site/dns_records"):
        let search =
          URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
            $0.name == "search"
          })?.value ?? ""
        let edge: JSON = [
          "id": "cdn", "type": "A", "name": "cdn.example.org", "content": "192.0.2.24",
          "ttl": .number(1), "proxied": .bool(true), "proxiable": .bool(true),
        ]
        response = .array([record, edge].filter {
          search.isEmpty || $0["name"].string.contains(search)
        })
      case ("GET", "/client/v4/zones/site/dns_records/entry"): response = record
      case ("PATCH", "/client/v4/zones/site/dns_records/entry"):
        guard let data = request.httpBody else { throw DeckError.unexpected }
        for (key, value) in try JSON(data: data).fields { record[key] = value }
        response = record
      case ("POST", "/client/v4/graphql"):
        let usage: JSON =
          ProcessInfo.processInfo.arguments.contains("-EmptyAIUsage")
          ? [] : [["sum": ["totalNeurons": .number(1560)]]]
        let analytics: JSON = [
          "data": ["viewer": ["accounts": [["usage": usage]]]]
        ]
        return try JSONEncoder().encode(analytics)
      case ("GET", _) where path.hasSuffix("/ai/models/search"):
        response = [["name": "@cf/baai/bge-base-en-v1.5"]]
      case ("GET", _) where path.hasSuffix("/cfd_tunnel"):
        response = [["id": "edge", "name": "home", "status": "healthy"]]
      case ("GET", _) where path.hasSuffix("/r2/buckets"):
        response = ["buckets": [["name": "assets"], ["name": "archive"]]]
      case ("GET", _) where path.hasSuffix("/workers/workers"):
        response = [["id": "weather", "name": "weather"]]
      case ("GET", _) where path.hasSuffix("/ai-gateway/gateways"): response = [["id": "assistant"]]
      case ("GET", _) where path.hasSuffix("/pages/projects"): response = [["name": "notes"]]
      case ("GET", _) where path.hasSuffix("/registrar/registrations"):
        response = [["domain_name": "example.org", "registry_expires_at": "2030-07-15"]]
      default: throw DeckError.unexpected
      }
      let envelope: JSON = ["success": .bool(true), "result": response]
      return try JSONEncoder().encode(envelope)
    }
  }
#endif
