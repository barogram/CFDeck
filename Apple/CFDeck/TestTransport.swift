#if DEBUG
  import Foundation

  // UI 自动化进程只访问内存里的数据。未匹配的路径直接失败，避免回落到网络。
  actor TestTransport {
    static let shared = TestTransport()
    private var record: JSON = [
      "id": "entry", "type": "A", "name": "blog.example.org", "content": "192.0.2.16",
      "ttl": .number(1), "proxied": .bool(false), "proxiable": .bool(true),
    ]
    private var worker: JSON = [
      "id": "worker-id", "name": "weather", "logpush": .bool(false),
      "observability": ["enabled": .bool(true), "logs": ["persist": .bool(true)]],
      "tags": ["regional", "api"],
    ]
    private var mailRule: JSON = [
      "id": "test-refactor-mail", "tag": "test-refactor-mail", "name": "",
      "enabled": .bool(true), "priority": .number(47),
      "source": "api",
      "matchers": [["type": "literal", "field": "to", "value": "shop@example.org"]],
      "actions": [["type": "forward", "value": ["owner@example.net"]]],
    ]
    private var bucketPolicies: [String: JSON] = [
      "cors": [], "lifecycle": [],
    ]
    func reply(_ request: URLRequest, accountID: String) throws -> Data {
      guard let url = request.url else { throw DeckError.unexpected }
      let path = url.path
      let bucketPath = "/client/v4/accounts/" + accountID + "/r2/buckets/assets"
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
      case ("GET", "/client/v4/zones"):
        if ProcessInfo.processInfo.arguments.contains("-OverviewFixtures") {
          response = [
            zone,
            ["id": "docs", "name": "example.net", "status": "active"],
            ["id": "home", "name": "example.com", "status": "active"],
          ]
        } else {
          response = [zone]
        }
      case ("GET", "/client/v4/zones/site"): response = zone
      case ("GET", "/client/v4/zones/site/email/routing"):
        response = ["enabled": .bool(true), "name": "example.org"]
      case ("GET", "/client/v4/zones/site/email/routing/rules"):
        response = .array([mailRule])
      case ("GET", "/client/v4/zones/site/email/routing/rules/test-refactor-mail"):
        response = mailRule
      case ("GET", "/client/v4/zones/site/email/routing/rules/catch_all"):
        response = [
          "id": "catch-all", "name": "", "source": "api", "enabled": .bool(false),
          "matchers": [["type": "all"]], "actions": [["type": "drop"]],
        ]
      case ("GET", _) where path == "/client/v4/accounts/" + accountID + "/email/routing/addresses":
        response = [["id": "verified-address", "email": "owner@example.net",
          "verified": "2026-12-20T10:00:00Z"]]
      case ("PUT", "/client/v4/zones/site/email/routing/rules/test-refactor-mail"):
        guard let data = request.httpBody else { throw DeckError.unexpected }
        let body = try JSON(data: data)
        guard Set(body.fields.keys).isSubset(of: ["name", "enabled", "priority", "matchers", "actions", "source"]),
          body["source"] == "api", body["name"] == "",
          body["priority"] == .number(47),
          body["actions"] == mailRule["actions"],
          body["matchers"].items.count == 1,
          body["matchers"].items.first?["value"] == "support@example.org",
          body["enabled"] == .bool(false)
        else { throw DeckError.unexpected }
        for (key, value) in body.fields { mailRule[key] = value }
        mailRule["modified"] = "2026-12-25T10:00:00Z"
        response = mailRule
      case ("GET", "/client/v4/zones/site/dns_records"):
        let search =
          URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
            $0.name == "search"
          })?.value ?? ""
        let edge: JSON = [
          "id": "cdn", "type": "A", "name": "cdn.example.org", "content": "192.0.2.24",
          "ttl": .number(1), "proxied": .bool(true), "proxiable": .bool(true),
        ]
        response = .array(
          [record, edge].filter {
            search.isEmpty || $0["name"].string.contains(search)
          })
      case ("GET", "/client/v4/zones/site/dns_records/entry"): response = record
      case ("PATCH", "/client/v4/zones/site/dns_records/entry"):
        guard let data = request.httpBody else { throw DeckError.unexpected }
        for (key, value) in try JSON(data: data).fields { record[key] = value }
        response = record
      case ("POST", "/client/v4/graphql"):
        guard let body = request.httpBody else { throw DeckError.unexpected }
        let query = try JSON(data: body)
        if query["query"].string.contains("httpRequestsAdaptiveGroups") {
          let iso = ISO8601DateFormatter()
          guard let start = iso.date(from: query["variables"]["from"].string) else {
            throw DeckError.unexpected
          }
          var rows = [JSON]()
          let traffic = [
            15, 22, 39, 18, 6, 4, 2, 3, 12, 37, 65, 58, 79, 96, 62, 57, 71, 54, 59, 84, 64, 37, 25,
            21,
          ]
          if query["variables"]["zones"].items.contains("site") {
            for (i, n) in traffic.enumerated() {
              let stamp = iso.string(from: start.addingTimeInterval(Double(i) * 3600))
              rows.append([
                "dimensions": ["datetimeHour": .string(stamp)], "count": .number(Decimal(n * 80)),
                "sum": [
                  "visits": .number(Decimal(n * 4)),
                  "edgeResponseBytes": .number(Decimal(n * 857000)),
                ],
              ])
            }
          }
          let zones = query["variables"]["zones"].items.map { id -> JSON in
            ["zoneTag": id, "traffic": id == "docs" ? [] : .array(rows)]
          }
          let data: JSON = ["data": ["viewer": ["zones": .array(zones)]]]
          return try JSONEncoder().encode(data)
        }
        if query["query"].string.contains("workersInvocationsAdaptive") {
          let totals: JSON = ["requests": .number(14728), "errors": .number(0)]
          let stats: JSON = ["totals": [["sum": totals]], "failures": []]
          let data: JSON = ["data": ["viewer": ["accounts": [stats]]]]
          return try JSONEncoder().encode(data)
        }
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
      case ("GET", _) where path == bucketPath:
        response = ["name": "assets", "location": "APAC", "storage_class": "Standard"]
      case ("GET", _) where path == bucketPath + "/cors" || path == bucketPath + "/lifecycle":
        response = ["rules": bucketPolicies[url.lastPathComponent] ?? []]
      case ("PUT", _) where path == bucketPath + "/cors" || path == bucketPath + "/lifecycle":
        guard let body = request.httpBody,
          case .array(let rules) = try JSON(data: body)["rules"] else { throw DeckError.unexpected }
        bucketPolicies[url.lastPathComponent] = .array(rules)
        response = [:]
      case ("DELETE", _) where path == bucketPath + "/cors" || path == bucketPath + "/lifecycle":
        bucketPolicies[url.lastPathComponent] = []
        response = [:]
      case ("GET", _) where path.hasSuffix("/r2/buckets"):
        response = ["buckets": [["name": "assets"], ["name": "archive"]]]
      case ("GET", _) where path.hasSuffix("/workers/workers"):
        response = [worker]
      case ("GET", _) where path.hasSuffix("/workers/workers/worker-id"):
        response = worker
      case ("PATCH", _) where path.hasSuffix("/workers/workers/worker-id"):
        guard let data = request.httpBody, try JSON(data: data) == ["name": "weather-edge"] else {
          throw DeckError.unexpected
        }
        worker["name"] = "weather-edge"
        response = worker
      case ("GET", _) where path == bucketPath + "/domains/managed":
        response = ["bucketId":"fixture", "domain":"pub-assets.r2.dev", "enabled":.bool(false)]
      case ("GET", _) where path.hasSuffix("/ai-gateway/gateways"): response = [["id": "assistant"]]
      case ("GET", _) where path.hasSuffix("/pages/projects"): response = [["name": "notes"]]
      case ("GET", _) where path.hasSuffix("/registrar/registrations"):
        let date = ISO8601DateFormatter().string(from: Date().addingTimeInterval(12 * 86400))
        response = [
          ["domain_name": "example.org", "registry_expires_at": .string(date)],
          ["domain_name": "example.net", "registry_expires_at": "2030-07-15"],
        ]
      default: throw DeckError.unexpected
      }
      let envelope: JSON = ["success": .bool(true), "result": response]
      return try JSONEncoder().encode(envelope)
    }
  }
#endif
