import Foundation

struct WorkerControls: Sendable {
  let api: API
  let script: String

  private func object(_ suffix: String) async throws -> JSON {
    let value = try await api.json("GET", script + suffix)
    guard case .object = value else { throw DeckError.unexpected }
    return value
  }

  func schedules() async throws -> JSON {
    let value = try await object("/schedules")
    guard case .array(let rows) = value["schedules"],
      rows.allSatisfy({ !$0["cron"].string.isEmpty })
    else { throw DeckError.unexpected }
    return value["schedules"]
  }

  static func scheduleBody(_ expressions: [String]) throws -> JSON {
    let values = expressions.map(\.trimmed)
    guard Set(values).count == values.count,
      values.allSatisfy({ expression in
        expression.split(whereSeparator: \.isWhitespace).count == 5
          && expression.range(of: #"^[0-9A-Za-z*/?,\-#LW\s]+$"#, options: .regularExpression) != nil
          && expression.utf8.count <= 256
      })
    else { throw DeckError("Cron 需为五段表达式，且不能重复", "Use distinct five-field Cron expressions") }
    return .array(values.map { ["cron": .string($0)] })
  }

  private static func cronValues(_ rows: JSON) -> [String] {
    rows.items.map { $0["cron"].string }.sorted()
  }

  func saveSchedules(expected: JSON, expressions: [String]) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    let payload = try Self.scheduleBody(expressions)
    guard try await schedules() == expected else { throw DeckError.conflict }
    _ = try await api.json("PUT", script + "/schedules", body: payload)
    guard try await Self.cronValues(schedules()) == Self.cronValues(payload) else {
      throw DeckError("请求已提交，回读结果尚未一致，请刷新后核对", "Request submitted. Refresh to verify the schedules")
    }
  }

  func subdomain() async throws -> JSON {
    let value = try await object("/subdomain")
    guard case .bool = value["enabled"], case .bool = value["previews_enabled"] else {
      throw DeckError.unexpected
    }
    return value
  }

  func saveSubdomain(expected: JSON, enabled: Bool, previews: Bool) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    guard try await subdomain() == expected else { throw DeckError.conflict }
    let next: JSON = ["enabled": .bool(enabled), "previews_enabled": .bool(previews)]
    _ = try await api.json("POST", script + "/subdomain", body: next)
    let actual = try await subdomain()
    guard actual["enabled"] == next["enabled"],
      actual["previews_enabled"] == next["previews_enabled"]
    else {
      throw DeckError(
        "请求已提交，回读结果尚未一致，请刷新后核对", "Request submitted. Refresh to verify the access settings")
    }
  }

  func settings() async throws -> JSON { try await object("/script-settings") }
  func versionSettings() async throws -> JSON { try await object("/settings") }

  static func settingsBody(expected: JSON, logpush: Bool, tags: String, observability: Bool? = nil)
    throws -> JSON
  {
    let values = tags.split(separator: "\n").map { String($0).trimmed }.filter { !$0.isEmpty }
    guard values.count <= 10, Set(values).count == values.count,
      values.allSatisfy({ $0.utf8.count <= 1024 && !$0.contains(",") && !$0.contains("&") })
    else {
      throw DeckError("标签最多 10 个，不可重复或含逗号与 &", "Use up to 10 distinct tags without commas or &")
    }
    var body: JSON = [:]
    if (expected["logpush"] == .bool(true)) != logpush { body["logpush"] = .bool(logpush) }
    if let observability, (expected["observability"]["enabled"] == .bool(true)) != observability {
      var value = expected["observability"]
      if value == .null { value = [:] }
      guard case .object = value else { throw DeckError.unexpected }
      value["enabled"] = .bool(observability)
      body["observability"] = value
    }
    let nextTags = JSON.array(values.map(JSON.string))
    if expected["tags"].items != nextTags.items { body["tags"] = nextTags }
    return body
  }

  func saveSettings(expected: JSON, body: JSON) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    guard !body.fields.isEmpty,
      body.fields.keys.allSatisfy({ ["logpush", "tags", "observability"].contains($0) })
    else {
      throw DeckError.unexpected
    }
    guard try await settings() == expected else { throw DeckError.conflict }
    _ = try await api.json("PATCH", script + "/script-settings", body: body)
    let actual = try await settings()
    guard body.fields.allSatisfy({ actual[$0.key] == $0.value }) else {
      throw DeckError(
        "请求已提交，回读结果尚未一致，请刷新后核对", "Request submitted. Refresh to verify the script settings")
    }
  }

  func latestDeployment() async throws -> JSON {
    let value = try await object("/deployments")
    guard case .array(let list) = value["deployments"] else { throw DeckError.unexpected }
    return list.first ?? .null
  }

  static func trafficBody(first: String, second: String, percentage: Int, message: String) throws
    -> JSON
  {
    guard UUID(uuidString: first) != nil, UUID(uuidString: second) != nil, first != second,
      (1...99).contains(percentage), message.utf8.count <= 1000
    else {
      throw DeckError("请选择两个不同版本并分配流量", "Choose two different versions and allocate traffic")
    }
    return [
      "strategy": "percentage",
      "versions": [
        ["version_id": .string(first), "percentage": .number(Decimal(percentage))],
        ["version_id": .string(second), "percentage": .number(Decimal(100 - percentage))],
      ],
      "annotations": ["workers/message": .string(message)],
    ]
  }

  func deploy(expected: JSON, body: JSON) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    let versions = body["versions"].items
    guard body["strategy"] == .string("percentage"), versions.count == 2,
      versions.allSatisfy({ UUID(uuidString: $0["version_id"].string) != nil }),
      Set(versions.map { $0["version_id"].string }).count == 2
    else { throw DeckError.unexpected }
    var total: Decimal = 0
    for version in versions {
      guard case .number(let percentage) = version["percentage"], percentage > 0, percentage < 100
      else {
        throw DeckError.unexpected
      }
      total += percentage
    }
    guard total == 100 else { throw DeckError.unexpected }
    guard try await latestDeployment() == expected else { throw DeckError.conflict }
    _ = try await api.json("POST", script + "/deployments", body: body)
    let current = try await latestDeployment()
    func allocations(_ value: JSON) -> [String: JSON] {
      value["versions"].items.reduce(into: [:]) { $0[$1["version_id"].string] = $1["percentage"] }
    }
    guard allocations(current) == allocations(body), current["strategy"] == body["strategy"] else {
      throw DeckError(
        "部署已提交，回读结果尚未一致，请刷新后核对流量", "Deployment submitted. Refresh to verify traffic allocation")
    }
  }
}
