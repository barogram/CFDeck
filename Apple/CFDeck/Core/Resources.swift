import Foundation

enum Resource: String, Sendable, CaseIterable {
  case zones, registrar, buckets, bucketDomains, workers, scripts, versions, deployments
  case workerDomains, workerRoutes, pages, pageDomains, pageBuilds, gateways, gatewayDomains, logs,
    routes,
    routeVersions, routeDeployments
  case certificates, origins, aliases, secrets

  var label: (String, String) {
    switch self {
    case .zones: return ("站点", "Sites")
    case .registrar: return ("域名注册", "Registrar")
    case .buckets: return ("R2 存储桶", "R2 buckets")
    case .bucketDomains, .workerDomains, .pageDomains, .gatewayDomains:
      return ("自定义域名", "Custom domains")
    case .workers: return ("Workers", "Workers")
    case .scripts: return ("已部署脚本", "Deployed scripts")
    case .versions, .routeVersions: return ("版本", "Versions")
    case .deployments, .routeDeployments: return ("部署历史", "Deployments")
    case .workerRoutes: return ("Worker 路由", "Worker routes")
    case .pages: return ("Pages 项目", "Pages projects")
    case .pageBuilds: return ("构建与部署", "Builds & deployments")
    case .gateways: return ("AI 网关", "AI Gateway")
    case .logs: return ("请求日志", "Request logs")
    case .routes: return ("动态路由", "Dynamic routes")
    case .certificates: return ("边缘证书", "Edge certificates")
    case .origins: return ("源站证书", "Origin certificates")
    case .aliases: return ("模型别名", "Model aliases")
    case .secrets: return ("加密变量", "Secrets")
    }
  }

  var service: Product {
    switch self {
    case .zones, .certificates, .origins: return .domains
    case .registrar: return .registrar
    case .buckets, .bucketDomains: return .r2
    case .pages, .pageDomains, .pageBuilds: return .pages
    case .gateways, .gatewayDomains, .logs, .routes, .routeVersions, .routeDeployments, .aliases:
      return .gateway
    default: return .workers
    }
  }
  var create: String? {
    switch self {
    case .zones, .buckets, .bucketDomains, .workers, .workerRoutes, .pages, .pageDomains, .gateways,
      .gatewayDomains,
      .routes, .routeVersions, .aliases:
      return "POST"
    case .workerDomains, .secrets: return "PUT"
    default: return nil
    }
  }
  var update: String? {
    switch self {
    case .zones, .registrar, .workers, .pages, .buckets, .routes, .logs: return "PATCH"
    case .workerRoutes, .workerDomains, .gateways, .bucketDomains, .secrets, .aliases: return "PUT"
    default: return nil
    }
  }
  var canDelete: Bool {
    ![
      .registrar, .scripts, .versions, .deployments, .logs, .routeVersions, .routeDeployments,
      .certificates, .origins,
    ].contains(self)
  }
  func identifier(_ row: JSON) -> String {
    switch self {
    case .buckets, .pages, .pageDomains, .secrets: return row["name"].string
    case .registrar: return row.first("domain_name", "name", "domain")
    case .gatewayDomains: return row["hostname"].string
    case .bucketDomains: return row.first("domain", "hostname")
    case .routeVersions: return row["version_id"].string
    case .routeDeployments: return row["deployment_id"].string
    default: return row["id"].string
    }
  }

  func title(_ row: JSON) -> String {
    switch self {
    case .logs: return row.first("model", "provider", "id")
    case .pageBuilds: return row.first("url", "short_id", "id")
    case .certificates, .origins:
      return row["hosts"].items.first?.string ?? row["hostnames"].items.first?.string
        ?? identifier(row)
    default:
      return row.first(
        "name", "domain_name", "domain", "hostname", "pattern", "alias", "id", "version_id",
        "deployment_id")
    }
  }

  func subtitle(_ row: JSON) -> String {
    let values: [String]
    switch self {
    case .registrar:
      values = [row.first("registry_expires_at", "expires_at", "expires_on"), row["status"].string]
    case .buckets: values = [row["location"].string, row["storage_class"].string]
    case .pages:
      values = [
        row["production_branch"].string, row["latest_deployment"]["latest_stage"]["status"].string,
      ]
    case .pageBuilds: values = [row["environment"].string, row["latest_stage"]["status"].string]
    case .logs:
      values = [
        row.first("provider", "provider_id"), row["status_code"].string, row["created_at"].string,
      ]
    case .gateways: values = ["TTL " + row["cache_ttl"].string, row["created_at"].string]
    default:
      values = [
        row.first("status", "service", "decision", "script", "type", "active"),
        row.first("deployed_on", "modified_on", "created_on", "created_at", "expires_on"),
      ]
    }
    return values.filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

struct PageResult: Sendable {
  let rows: [JSON]
  let cursor: String?
  let more: Bool
  let total: Int?
}

struct Endpoint: Sendable {
  let kind: Resource
  let path: String
  var query: [String: String] = [:]
  var api: API

  init(_ kind: Resource, api: API, parent: String = "", zoneID: String = "") {
    self.api = api
    self.kind = kind
    let account = api.root
    switch kind {
    case .zones: path = "/zones"
    case .registrar:
      path = account + "/registrar/registrations"
      query = ["sort_by": "registry_expires_at", "direction": "asc"]
    case .buckets: path = account + "/r2/buckets"
    case .bucketDomains: path = parent + "/domains/custom"
    case .workers: path = account + "/workers/workers"
    case .scripts: path = account + "/workers/scripts"
    case .workerDomains:
      path = account + "/workers/domains"
      if !parent.isEmpty { query["service"] = parent }
    case .workerRoutes: path = "/zones/" + zoneID + "/workers/routes"
    case .versions, .routeVersions: path = parent + "/versions"
    case .deployments, .routeDeployments: path = parent + "/deployments"
    case .secrets: path = parent + "/secrets"
    case .pages: path = account + "/pages/projects"
    case .pageDomains: path = parent + "/domains"
    case .pageBuilds: path = parent + "/deployments"
    case .gateways: path = account + "/ai-gateway/gateways"
    case .gatewayDomains: path = parent + "/custom-domains"
    case .logs: path = parent + "/logs"
    case .routes: path = parent + "/routes"
    case .aliases: path = parent + "/model_aliases"
    case .certificates: path = "/zones/" + zoneID + "/ssl/certificate_packs"
    case .origins:
      path = "/certificates"
      query = ["zone_id": zoneID]
    }
  }

  func itemPath(_ row: JSON) throws -> String {
    let id = kind.identifier(row)
    guard !id.isEmpty, id != ".", id != ".." else { throw DeckError.unexpected }
    return path + "/" + id.segment
  }

  func shortcut(for row: JSON) -> Endpoint? {
    switch kind {
    case .scripts, .workers:
      // Worker 元数据按 ID 寻址，脚本版本接口按名称寻址。
      let name = kind == .workers ? row["name"].string : kind.identifier(row)
      guard !name.isEmpty, name != ".", name != ".." else { return nil }
      return Endpoint(.versions, api: api, parent: api.root + "/workers/scripts/" + name.segment)
    case .pages, .gateways:
      guard let path = try? itemPath(row) else { return nil }
      return Endpoint(kind == .pages ? .pageBuilds : .logs, api: api, parent: path)
    default: return nil
    }
  }

  func page(_ number: Int = 1, cursor: String? = nil) async throws -> PageResult {
    var params = query
    if [.buckets, .registrar].contains(kind) {
      params["cursor"] = cursor
      params["per_page"] = "50"
    } else if ![.scripts, .workerRoutes, .deployments, .bucketDomains, .secrets, .workerDomains]
      .contains(kind)
    {
      params["page"] = String(number)
      params["per_page"] = [.pages, .pageBuilds].contains(kind) ? "10" : "25"
    }
    let data = try await api.request("GET", path, query: params)
    return try decodePage(data, number: number)
  }

  func decodePage(_ data: Data, number: Int) throws -> PageResult {
    let json = try JSON(data: data)
    guard let value = json.fields["result"] ?? json.fields["data"] else {
      throw DeckError.unexpected
    }
    let keys = [
      "buckets", "domains", "items", "deployments", "routes", "versions", "registrations",
      "aliases", "model_aliases",
    ]
    let rows: [JSON]
    if case .array(let items) = value {
      rows = items
    } else if let array = keys.compactMap({ value.fields[$0] }).first,
      case .array(let items) = array
    {
      rows = items
    } else {
      throw DeckError.unexpected
    }
    let info = json["result_info"] == .null ? json["data"] : json["result_info"]
    let after = info.first("cursor", "next_cursor")
    let total = Int(info["total_count"].string)
    let count = Int(info["per_page"].string) ?? 25
    let pages = Int(info["total_pages"].string)
    let more: Bool
    if [.buckets, .registrar].contains(kind) {
      more = !after.isEmpty
    } else if let pages {
      more = number < pages
    } else if let total {
      more = number * count < total
    } else {
      more =
        count > 0 && rows.count == count && info["per_page"] != .null
        && ![.scripts, .workerRoutes, .deployments, .bucketDomains, .secrets, .workerDomains]
          .contains(kind)
    }
    return PageResult(rows: rows, cursor: after.isEmpty ? nil : after, more: more, total: total)
  }

  @discardableResult
  func change(_ row: JSON?, payload: JSON) async throws -> DeckError? {
    guard api.allowWrites, let method = row == nil ? kind.create : kind.update else {
      throw DeckError.denied
    }
    if kind == .zones && row == nil && payload["account"]["id"].string != api.accountID {
      throw DeckError.conflict
    }
    if row == nil && (kind == .workerDomains || kind == .secrets) {
      let key = kind == .secrets ? "name" : "hostname"
      // 从某个 Worker 进入域名列表时有 service 过滤，查重必须覆盖整个账户。
      var unfiltered = self
      unfiltered.query.removeValue(forKey: "service")
      let rows = try await unfiltered.page().rows
      if rows.contains(where: {
        $0[key].string.caseInsensitiveCompare(payload[key].string) == .orderedSame
      }) {
        throw DeckError("该名称已存在，请从列表中编辑", "This name already exists. Edit the existing item.")
      }
    }
    var target = path
    if let row {
      if [.workerDomains, .secrets].contains(kind) {
        let key = kind == .secrets ? "name" : "hostname"
        guard payload[key] == row[key] else { throw DeckError.conflict }
      } else {
        target = try itemPath(row)
      }
      try await verifyRevision(row, changing: Set(payload.fields.keys))
    }
    if kind == .buckets, row != nil {
      var req = try api.build("PATCH", target)
      req.setValue(payload["storageClass"].string, forHTTPHeaderField: "cf-r2-storage-class")
      _ = try await api.send(req)
      return nil
    }
    let response = try await api.json(method, target, body: payload)
    if kind == .logs {
      // 部分日志接口只确认提交，不会返回评分字段，不能把 HTTP 200 当成已核对。
      let note = DeckError(
        "评分已提交，接口未返回可核对的评分。", "Rating submitted. The API did not confirm its value.")
      do {
        let updated = try await api.json("GET", target)
        guard updated["id"] == row?["id"],
          payload.fields.allSatisfy({ updated[$0.key] == $0.value })
        else { return note }
        return nil
      } catch {
        return DeckError("评分已提交，重新读取失败，请刷新日志。", "Rating submitted. Refresh the log to verify.")
      }
    }
    if kind == .gatewayDomains, !response["cname_target"].string.isEmpty {
      let cname = response["cname_target"].string
      return DeckError("请将该域名的 CNAME 指向 " + cname, "Point the domain’s CNAME to " + cname)
    }
    // Worker 路径使用不随改名变化的 ID，Pages 确认时则必须按新项目名寻址。
    if kind == .workers || kind == .pages {
      let note = DeckError(
        "修改已提交，但未能核对结果，请刷新列表后检查。", "Submitted, but verification failed. Refresh the list to check.")
      let identity = row ?? response
      let expectedName = payload["name"] == .null ? identity["name"] : payload["name"]
      guard !identity["id"].string.isEmpty, !expectedName.string.isEmpty else { return note }
      let key = kind == .workers ? identity["id"].string : expectedName.string
      do {
        let actual = try await api.json("GET", path + "/" + key.segment)
        guard actual["id"] == identity["id"], actual["name"] == expectedName,
          payload.fields.allSatisfy({ Self.matches($0.value, actual[$0.key]) })
        else { return note }
      } catch { return note }
    }
    return nil
  }

  // 服务端会补全可观测性与构建配置默认值，仅核对本次提交的键。
  private static func matches(_ expected: JSON, _ actual: JSON) -> Bool {
    if case .object(let fields) = expected, case .object = actual {
      return fields.allSatisfy { matches($0.value, actual[$0.key]) }
    }
    return expected == actual
  }

  func remove(_ row: JSON, confirmation: String) async throws {
    guard kind.canDelete, api.allowWrites, !confirmation.isEmpty, confirmation == kind.title(row)
    else { throw DeckError.denied }
    let target = try itemPath(row)
    try await verifyRevision(row)
    _ = try await api.request("DELETE", target)
  }

  func verifyRevision(_ row: JSON, changing keys: Set<String> = []) async throws {
    if kind == .secrets {
      guard try await page().rows.contains(row) else { throw DeckError.conflict }
      return
    }
    guard
      ![.scripts, .deployments, .routeDeployments, .routeVersions].contains(kind)
    else { return }
    let current = try await api.json("GET", itemPath(row))
    if kind == .zones && current["account"]["id"].string != api.accountID {
      throw DeckError.conflict
    }
    guard kind.identifier(current) == kind.identifier(row),
      row["id"] == .null || current["id"] == row["id"],
      keys.allSatisfy({ row[$0] == current[$0] })
    else { throw DeckError.conflict }
    // PUT 会重写整份配置。即使服务未返回时间戳，也要拦住编辑期间新增的安全或计费字段。
    if kind.update == "PUT", current != row { throw DeckError.conflict }
    for key in [
      "modified_at", "auto_renew", "authentication", "collect_logs", "minTLS",
      "rate_limiting_interval", "models",
      "routing", "modified_on", "updated_at", "updated_on", "creation_date", "name", "domain",
      "pattern", "script", "decision", "paused", "enabled", "production_branch", "storage_class",
      "cache_ttl", "rate_limiting_limit", "session_duration", "include", "exclude", "require",
    ] where row[key] != .null {
      guard current[key] == row[key] else { throw DeckError.conflict }
    }
  }
}
