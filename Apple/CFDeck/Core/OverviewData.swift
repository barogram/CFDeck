import Foundation

struct TrafficDay: Sendable {
  struct Hour: Identifiable, Sendable {
    let id: Int
    let requests: Int64
    let bytes: Int64
    let visits: Int64
  }

  let start: Date
  let hours: [Hour]
  let total: Hour

  fileprivate static func decode(_ zone: JSON, start: Date, iso: ISO8601DateFormatter) throws
    -> Self
  {
    guard case .array(let rows) = zone["traffic"] else { throw DeckError.unexpected }
    var hours = [Hour]()
    var seen = Set<Int>()
    func count(_ value: JSON) throws -> Int64 {
      guard case .number(let number) = value, number >= 0,
        let count = Int64(NSDecimalNumber(decimal: number).stringValue)
      else { throw DeckError.unexpected }
      return count
    }
    for row in rows {
      guard let stamp = iso.date(from: row["dimensions"]["datetimeHour"].string),
        let index = Int(exactly: stamp.timeIntervalSince(start) / 3600),
        (0..<24).contains(index), seen.insert(index).inserted
      else { throw DeckError.unexpected }
      hours.append(
        Hour(
          id: index, requests: try count(row["count"]),
          bytes: try count(row["sum"]["edgeResponseBytes"]), visits: try count(row["sum"]["visits"])
        ))
    }
    return try Self(start: start, hours: hours)
  }

  fileprivate init(start: Date, hours: [Hour]) throws {
    self.start = start
    self.hours = hours.sorted { $0.id < $1.id }
    total = try hours.reduce(Hour(id: -1, requests: 0, bytes: 0, visits: 0)) { try $0.adding($1) }
  }
}

extension TrafficDay.Hour {
  fileprivate func adding(_ other: Self) throws -> Self {
    func sum(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
      let (value, overflow) = lhs.addingReportingOverflow(rhs)
      guard !overflow else { throw DeckError.unexpected }
      return value
    }
    return try Self(
      id: id, requests: sum(requests, other.requests),
      bytes: sum(bytes, other.bytes), visits: sum(visits, other.visits))
  }
}

struct TrafficReport: Sendable {
  let all: TrafficDay
  let domains: [String: TrafficDay]
  let failure: String?

  static func read(api: API, zoneIDs: [String], at date: Date) async throws -> Self {
    guard !zoneIDs.isEmpty, !zoneIDs.contains(""), Set(zoneIDs).count == zoneIDs.count else {
      throw DeckError.unexpected
    }
    // 统一使用 24 个完整小时。每批最多 10 个域名，返回顺序不一定与请求相同。
    let end = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 3600) * 3600)
    let start = end.addingTimeInterval(-86400)
    let iso = ISO8601DateFormatter()
    let limit = 10
    var days = [String: TrafficDay]()
    var failure: Error?
    for offset in stride(from: 0, to: zoneIDs.count, by: limit) {
      try Task.checkCancellation()
      let batch = zoneIDs.dropFirst(offset).prefix(limit)
      do {
        let viewer = try await api.analyticsViewer(
          """
          query Traffic($zones: [string!]!, $from: Time!, $to: Time!) {
            viewer { zones(filter: { zoneTag_in: $zones }) {
              zoneTag
              traffic: httpRequestsAdaptiveGroups(limit: 24, orderBy: [datetimeHour_ASC],
                filter: { datetime_geq: $from, datetime_lt: $to, requestSource: "eyeball" }) {
                count sum { edgeResponseBytes visits } dimensions { datetimeHour }
              }
            } }
          }
          """,
          variables: [
            "zones": .array(batch.map(JSON.string)), "from": .string(iso.string(from: start)),
            "to": .string(iso.string(from: end)),
          ])
        guard case .array(let zones) = viewer["zones"] else { throw DeckError.unexpected }
        let returned = Set(zones.map { $0["zoneTag"].string })
        guard returned.count == zones.count, returned.isSubset(of: batch) else {
          throw DeckError.unexpected
        }
        for zone in zones {
          do {
            days[zone["zoneTag"].string] = try TrafficDay.decode(zone, start: start, iso: iso)
          } catch {
            failure = failure ?? error
          }
        }
        if returned.count != batch.count { throw DeckError.unexpected }
      } catch {
        try Task.checkCancellation()
        failure = failure ?? error
        if let status = (error as? DeckError)?.status, status == 429 || status == 401 { break }
      }
    }
    try Task.checkCancellation()
    guard !days.isEmpty else { throw failure ?? DeckError.unexpected }
    // 保留空缺时段。先合并相同小时，再计算全日合计。
    var byHour = [Int: TrafficDay.Hour]()
    for day in days.values {
      for hour in day.hours {
        byHour[hour.id] = try byHour[hour.id]?.adding(hour) ?? hour
      }
    }
    let all = try TrafficDay(start: start, hours: Array(byHour.values))
    return Self(all: all, domains: days, failure: failure?.localizedDescription)
  }
}

extension API {
  func overviewRows(_ kind: Resource) async throws -> [JSON] {
    let endpoint = Endpoint(kind, api: self)
    var rows = [JSON]()
    var cursor: String?
    var ids = Set<String>()
    var number = 1
    while true {
      try Task.checkCancellation()
      let page = try await endpoint.page(number, cursor: cursor)
      for row in page.rows {
        let id = kind.identifier(row)
        guard !id.isEmpty, kind != .zones || !row["name"].string.isEmpty, ids.insert(id).inserted
        else {
          throw DeckError.unexpected
        }
        // 概览不保留 Pages 环境变量、部署配置等详情，点开资源时再取最新内容。
        switch kind {
        case .pages:
          let deployment = row["latest_deployment"]
          rows.append([
            "name": row["name"], "latest_deployment": [
              "id": deployment["id"], "environment": deployment["environment"],
              "latest_stage": ["status": deployment["latest_stage"]["status"]],
            ],
          ])
        case .workers:
          rows.append(["id": row["id"], "name": row["name"]])
        case .zones:
          rows.append([
            "id": row["id"], "name": row["name"], "status": row["status"], "paused": row["paused"],
          ])
        case .registrar:
          rows.append(.object(row.fields.filter {
            ["name", "domain_name", "domain", "registry_expires_at", "expires_at", "expires_on", "auto_renew", "status"].contains($0.key)
          }))
        default: rows.append(row)
        }
      }
      guard page.more else { return rows }
      guard !page.rows.isEmpty, cursor == nil || cursor != page.cursor else {
        throw DeckError.unexpected
      }
      cursor = page.cursor
      number += 1
    }
  }
}

extension JSON {
  var siteIsActive: Bool { self["status"].string == "active" && self["paused"] != .bool(true) }
}

struct WorkerActivity: Sendable {
  struct Failure: Sendable {
    let name: String
    let errors: Int64
  }
  let requests: Int64
  let errors: Int64
  let failures: [Failure]
  struct Usage: Sendable {
    let requests: Int64
    let errors: Int64
  }
  var byScript: [String: Usage] = [:]

  static func read(api: API, at date: Date, includeScripts: Bool = false) async throws -> Self? {
    let iso = ISO8601DateFormatter()
    // 总计独立查询，避免脚本排名的条数上限影响账户的总调用量。
    let result = try await api.analytics(
      """
      query WorkerHealth($account: string!, $from: Time!, $to: Time!) {
        viewer { accounts(filter: { accountTag: $account }) {
          totals: workersInvocationsAdaptive(limit: 1,
            filter: { datetime_geq: $from, datetime_lt: $to }) { sum { requests errors } }
          failures: workersInvocationsAdaptive(limit: \(includeScripts ? 1000 : 5), orderBy: [sum_errors_DESC],
            filter: { datetime_geq: $from, datetime_lt: $to }) { sum { requests errors } dimensions { scriptName } }
        } }
      }
      """,
      variables: [
        "account": .string(api.accountID),
        "from": .string(iso.string(from: date.addingTimeInterval(-86400))),
        "to": .string(iso.string(from: date)),
      ])
    guard case .array(let totals) = result["totals"], case .array(let scripts) = result["failures"]
    else { throw DeckError.unexpected }
    if totals.isEmpty && scripts.isEmpty { return nil }
    func value(_ field: JSON) throws -> Int64 {
      guard case .number = field, let n = Int64(field.string), n >= 0 else {
        throw DeckError.unexpected
      }
      return n
    }
    guard let sum = totals.first?["sum"] else { throw DeckError.unexpected }
    var stats: [String: Usage] = [:]
    let failures: [Failure] = try scripts.compactMap { row in
      let errors = try value(row["sum"]["errors"])
      let name = row["dimensions"]["scriptName"].string
      if includeScripts && !name.isEmpty {
        stats[name] = Usage(requests: try value(row["sum"]["requests"]), errors: errors)
      }
      return errors > 0 && !name.isEmpty ? Failure(name: name, errors: errors) : nil
    }
    return Self(
      requests: try value(sum["requests"]), errors: try value(sum["errors"]), failures: failures, byScript: stats)
  }
}

struct DomainRenewal: Identifiable {
  let row: JSON
  let date: Date
  let days: Int
  var id: String { Resource.registrar.identifier(row) }

  init?(_ row: JSON, now: Date) {
    let stamp = row.first("registry_expires_at", "expires_at", "expires_on")
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard
      let expiry = iso.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
        ?? (stamp.count == 10 ? ISO8601DateFormatter().date(from: stamp + "T00:00:00Z") : nil)
    else { return nil }
    let calendar = Calendar.current
    self.row = row
    date = expiry
    days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now),
        to: calendar.startOfDay(for: expiry)
      ).day ?? 0
  }
}
