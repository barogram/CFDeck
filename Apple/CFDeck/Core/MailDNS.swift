import Foundation

struct MailDNS: Equatable {
  let enabled: Bool
  let required: [JSON]
  let current: [JSON]

  // MX 与 SPF 共同决定邮件去向。遇到已有的外部邮件配置时，拒绝通过快捷入口替换。
  func conflicts(in zone: String) throws -> Bool {
    guard !required.isEmpty, required.contains(where: { $0["type"].string.uppercased() == "MX" })
    else {
      throw DeckError.unexpected
    }
    func identity(_ record: JSON) throws -> String {
      let owner = try DNSRules.owner(record["name"].string, zone: zone)
      let kind = record["type"].string.uppercased()
      var value = record["content"].string.trimmed.trimmingCharacters(
        in: CharacterSet(charactersIn: "\""))
      guard !value.isEmpty, ["MX", "TXT"].contains(kind) else { throw DeckError.unexpected }
      if kind == "MX" {
        if value.hasSuffix(".") { value.removeLast() }
        value = value.lowercased()
      }
      return owner + "|" + kind + "|" + value
    }
    let wanted = Set(try required.map(identity))
    for record in current {
      if !wanted.contains(try identity(record)) { return true }
    }
    return false
  }

  static func preview(zone: Zone, mail: API, dns: API) async throws -> MailDNS {
    guard dns.accountID == mail.accountID else { throw DeckError.conflict }
    let base = "/zones/" + zone.id.segment
    let live = try await dns.json("GET", base)
    guard live["id"].string == zone.id, live["name"].string == zone.name,
      live["account"]["id"].string == dns.accountID
    else { throw DeckError.conflict }
    let status = try await mail.json("GET", base + "/email/routing")
    let records = try await mail.json("GET", base + "/email/routing/dns")
    guard case .bool(let active) = status["enabled"], case .array(let required) = records else {
      throw DeckError.unexpected
    }
    var existing: [JSON] = []
    for kind in ["MX", "TXT"] {
      var page = 1
      while true {
        let data = try await dns.request(
          "GET", base + "/dns_records",
          query: ["name": zone.name, "type": kind, "page": String(page), "per_page": "100"])
        let response = try JSON(data: data)
        guard case .array(let items) = response["result"],
          let pages = Int(response["result_info"]["total_pages"].string)
        else { throw DeckError.unexpected }
        existing += items.filter {
          kind == "MX" || $0["content"].string.lowercased().contains("v=spf1")
        }
        if page >= pages { break }
        page += 1
      }
    }
    return MailDNS(
      enabled: active, required: required.sorted { $0.pretty < $1.pretty },
      current: existing.sorted { $0["id"].string < $1["id"].string })
  }

  func apply(zone: Zone, mail: API, dns: API, confirmation: String) async throws {
    guard mail.allowWrites, dns.allowWrites, confirmation == zone.name,
      try !conflicts(in: zone.name)
    else { throw DeckError.denied }
    guard try await Self.preview(zone: zone, mail: mail, dns: dns) == self else {
      throw DeckError.conflict
    }
    _ = try await mail.request(
      enabled ? "DELETE" : "POST", "/zones/" + zone.id.segment + "/email/routing/dns")
  }
}
