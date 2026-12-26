import Foundation

struct DomainEntry: Identifiable, Hashable, Sendable {
  let name: String
  let site: JSON?
  let registration: JSON?
  var id: String { name }

  static func key(_ name: String) -> String {
    let value = name.trimmed.lowercased()
    return value.hasSuffix(".") ? String(value.dropLast()) : value
  }

  static func merge(sites: [JSON], registrations: [JSON]) -> [Self] {
    var entries = [String: Self]()
    for site in sites {
      let name = key(site["name"].string)
      guard !name.isEmpty, !site["id"].string.isEmpty else { continue }
      entries[name] = Self(name: name, site: site, registration: nil)
    }
    // 只有完整域名相同才合并，子域名站点不能继承父域名的续费入口。
    for registration in registrations {
      let name = key(Resource.registrar.identifier(registration))
      guard !name.isEmpty else { continue }
      entries[name] = Self(name: name, site: entries[name]?.site, registration: registration)
    }
    return entries.values.sorted { $0.name < $1.name }
  }
}

enum RoutingState: Equatable, Sendable {
  case enabled, disabled, unconfigured, misconfigured, unlocked, unknown

  init(_ value: JSON) {
    switch value["status"].string {
    case "misconfigured", "misconfigured/locked": self = .misconfigured
    case "unconfigured": self = .unconfigured
    case "unlocked": self = .unlocked
    case "ready", "":
      switch value["enabled"] {
      case .bool(true): self = .enabled
      case .bool(false): self = .disabled
      default: self = .unknown
      }
    default: self = .unknown
    }
  }
}

struct RuleCount: Equatable, Sendable {
  let enabled: Int
  let total: Int
}

struct DomainReading: Sendable {
  var records: Int?
  var registrar: String?
  var renewal: DomainRenewal?
  var routingEnabled: Bool?
  var routing = RoutingState.unknown
  var rules: RuleCount?
  var catchAll: Bool?
  var issues = [String]()
  var lookupDenied = false

  static func read(
    _ entry: DomainEntry, account: Account, mail: Bool, now: Date,
    lookupAllowed: Bool = true
  ) async -> Self {
    var result = Self()
    if mail {
      guard let api = account.api(.email), let site = entry.site else { return result }
      let path = "/zones/" + site["id"].string.segment + "/email/routing"
      do {
        let settings = try await api.json("GET", path)
        result.routing = RoutingState(settings)
        if case .bool(let flag) = settings["enabled"] { result.routingEnabled = flag }
      } catch {
        result.issues.append(error.localizedDescription)
      }
      guard !Task.isCancelled else { return result }
      do { result.rules = try await api.mailRuleCount(path: path + "/rules") } catch {
        result.issues.append(error.localizedDescription)
      }
      guard !Task.isCancelled else { return result }
      do {
        let catchAll = try await api.json("GET", path + "/rules/catch_all")
        if case .bool(let enabled) = catchAll["enabled"] { result.catchAll = enabled }
      } catch { result.issues.append(error.localizedDescription) }
    } else {
      if let site = entry.site, let api = account.api(.domains) {
        do { result.records = try await api.dnsCount(zoneID: site["id"].string) } catch {
          result.issues.append(error.localizedDescription)
        }
      }
      guard !Task.isCancelled else { return result }
      if let registration = entry.registration {
        result.registrar = "Cloudflare"
        result.renewal = DomainRenewal(registration, now: now)
      } else if let api = account.api(.registrar) {
        guard lookupAllowed else {
          result.lookupDenied = true
          return result
        }
        do {
          // original_registrar 是接入当时的注册商。只保留当前查询里的注册商和到期日。
          let info = try await api.json(
            "GET", api.root + "/intel/whois", query: ["domain": entry.name])
          guard DomainEntry.key(info["domain"].string) == entry.name else {
            throw DeckError.unexpected
          }
          let name = info.first("registrar", "registrar_org").trimmed
          if !name.isEmpty { result.registrar = name }
          result.renewal = DomainRenewal(
            ["domain_name": .string(entry.name), "expires_at": info["expiration_date"]], now: now)
        } catch {
          result.lookupDenied = [401, 403].contains((error as? DeckError)?.status ?? 0)
          result.issues.append(error.localizedDescription)
        }
      }
    }
    return result
  }
}

extension API {
  func dnsCount(zoneID: String) async throws -> Int {
    let bytes = try await request(
      "GET", "/zones/" + zoneID.segment + "/dns_records",
      query: ["page": "1", "per_page": "1"])
    let page = try JSON(data: bytes)
    guard case .array(let rows) = page["result"] else { throw DeckError.unexpected }
    if let count = Int(page["result_info"]["total_count"].string), count >= rows.count {
      return count
    }
    guard page["result_info"]["total_pages"].string == "1" || rows.isEmpty else {
      throw DeckError.unexpected
    }
    return rows.count
  }

  func mailRuleCount(path: String) async throws -> RuleCount {
    var number = 1
    var enabled = 0
    var seen = Set<String>()
    while true {
      try Task.checkCancellation()
      let bytes = try await request("GET", path, query: ["page": String(number), "per_page": "50"])
      let page = try JSON(data: bytes)
      guard case .array(let rules) = page["result"] else { throw DeckError.unexpected }
      for rule in rules {
        let id = rule.first("id", "tag")
        guard !id.isEmpty, seen.insert(id).inserted, case .bool(let active) = rule["enabled"] else {
          throw DeckError.unexpected
        }
        if active { enabled += 1 }
      }
      let info = page["result_info"]
      let total = Int(info["total_count"].string)
      let pages = Int(info["total_pages"].string)
      let size = Int(info["per_page"].string) ?? 50
      let more = pages.map { number < $0 } ?? total.map { seen.count < $0 } ?? (rules.count >= size)
      if !more {
        guard total == nil || total == seen.count else { throw DeckError.unexpected }
        return RuleCount(enabled: enabled, total: seen.count)
      }
      guard !rules.isEmpty else { throw DeckError.unexpected }
      number += 1
    }
  }
}
