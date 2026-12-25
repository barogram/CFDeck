import Foundation

struct MailRuleDraft {
  let original: JSON?
  let catchAll: Bool
  var name, alias, action, destination, worker: String
  var enabled: Bool

  init(original: JSON?, catchAll: Bool) {
    self.original = original
    self.catchAll = catchAll
    let rule = original ?? .null
    name = rule["name"].string
    alias = rule["matchers"].items.first?["value"].string ?? ""
    enabled = rule["enabled"] != .bool(false)
    let operation = rule["actions"].items.first
    action = operation?["type"].string ?? "forward"
    let value = operation?["value"].items.first?.string ?? ""
    destination = action == "forward" ? value : ""
    worker = action == "worker" ? value : ""
  }

  // 顶层可能包含只读元数据。只比较会写回的配置，条件和动作则必须能完整表达。
  private func snapshot(_ rule: JSON) throws -> JSON {
    let unsupported = DeckError(
      "规则中有无法保留的条件或动作，未写入任何更改",
      "The rule contains conditions or actions that cannot be preserved. No changes were made.")
    guard rule["matchers"].items.count == 1, let matcher = rule["matchers"].items.first,
      rule["actions"].items.count == 1, let operation = rule["actions"].items.first,
      case .bool = rule["enabled"]
    else { throw unsupported }
    var normalizedMatcher: JSON = ["type": "all"]
    if !catchAll {
      guard case .string = matcher["value"] else { throw unsupported }
      normalizedMatcher = ["type": "literal", "field": "to", "value": matcher["value"]]
    }
    guard matcher.fields.filter({ $0.value != .null }) == normalizedMatcher.fields,
      operation.fields.allSatisfy({ ["type", "value"].contains($0.key) || $0.value == .null })
    else { throw unsupported }
    var normalizedAction: JSON = ["type": operation["type"]]
    switch operation["type"] {
    case "drop":
      guard operation["value"] == .null || operation["value"] == [] else { throw unsupported }
    case "forward", "worker":
      guard operation["value"].items.count == 1, case .string = operation["value"].items[0] else {
        throw unsupported
      }
      normalizedAction["value"] = operation["value"]
    default: throw unsupported
    }
    let source = rule["source"] == .null ? JSON.string("api") : rule["source"]
    guard source == "api" || (source == "wrangler" && !rule["owner_worker_tag"].string.isEmpty)
    else {
      throw DeckError("无法确认规则归属，请刷新", "Unable to verify rule ownership. Refresh and try again.")
    }
    var fields: JSON = [
      "name": .string(rule["name"].string), "enabled": rule["enabled"],
      "actions": [normalizedAction], "matchers": [normalizedMatcher], "source": source,
    ]
    if rule["owner_worker_tag"] != .null { fields["owner_worker_tag"] = rule["owner_worker_tag"] }
    if !catchAll && rule["priority"] != .null { fields["priority"] = rule["priority"] }
    return fields
  }

  func payload(zone: Zone) throws -> JSON {
    var body: JSON = [:]
    if let original {
      guard catchAll || !original.first("id", "tag").isEmpty else { throw DeckError.unexpected }
      body = try snapshot(original)
    } else if catchAll {
      throw DeckError.conflict
    }
    guard name.count <= 256 else {
      throw DeckError("规则名称不能超过 256 个字符", "Use up to 256 characters for the rule name.")
    }
    body["name"] = .string(name)
    body["enabled"] = .bool(enabled)
    if !catchAll {
      let parts = alias.trimmed.components(separatedBy: "@")
      guard parts.count == 2, !parts[0].isEmpty, !parts[0].contains(where: \.isWhitespace),
        parts[1].lowercased() == zone.name.lowercased(), alias.trimmed.count <= 90
      else {
        throw DeckError(
          "请填写 \(zone.name) 下的完整邮箱别名，最多 90 个字符",
          "Enter a full alias at \(zone.name) with up to 90 characters.")
      }
      body["matchers"] = [["type": "literal", "field": "to", "value": .string(alias.trimmed)]]
    }
    switch action {
    case "drop": body["actions"] = [["type": "drop"]]
    case "forward", "worker":
      let value = action == "forward" ? destination : worker.trimmed
      guard !value.isEmpty else {
        throw action == "forward"
          ? DeckError("请选择已验证的目的地址", "Choose a verified destination.")
          : DeckError("请填写 Worker 名称", "Enter a Worker name.")
      }
      guard value.count <= 90 else {
        throw DeckError(
          "目的地址或 Worker 名称不能超过 90 个字符",
          "Use up to 90 characters for the destination or Worker name.")
      }
      body["actions"] = [["type": .string(action), "value": [.string(value)]]]
    default: throw DeckError.unexpected
    }
    return body
  }

  // 写入成功后如果无法确认回读结果，让列表刷新并提示核对，避免重复提交新规则。
  func save(api: API, zone: Zone) async throws -> Bool {
    guard api.allowWrites else { throw DeckError.denied }
    let body = try payload(zone: zone)
    let base = "/zones/" + zone.id.segment
    let live = try await api.json("GET", base)
    guard live["id"].string == zone.id, live["name"].string == zone.name,
      live["account"]["id"].string == api.accountID
    else { throw DeckError.conflict }
    if action == "forward" {
      let addresses = try await api.mailAddresses()
      guard addresses.contains(where: { $0.verifiedEmail == destination }) else {
        throw DeckError(
          "目的地址未验证或已移除，请重新选择",
          "Select a verified destination. This one is unverified or has been removed.")
      }
    }
    let rules = base + "/email/routing/rules"
    var target = rules
    if let original {
      let id = original.first("id", "tag")
      target += catchAll ? "/catch_all" : "/" + id.segment
      let latest = try await api.json("GET", target)
      guard latest.first("id", "tag") == id, try snapshot(latest) == snapshot(original)
      else { throw DeckError.conflict }
    }
    let saved = try await api.json(original == nil ? "POST" : "PUT", target, body: body)
    let savedID = saved.first("id", "tag")
    if original == nil {
      guard !savedID.isEmpty else { return false }
      target += "/" + savedID.segment
    }
    do {
      let current = try await api.json("GET", target)
      let expectedID = original?.first("id", "tag") ?? savedID
      guard current.first("id", "tag") == expectedID else { return false }
      var expected = try snapshot(body)
      let actual = try snapshot(current)
      if expected["priority"] == .null, actual["priority"] != .null {
        expected["priority"] = actual["priority"]
      }
      return expected == actual
    } catch { return false }
  }
}

extension JSON {
  var verifiedEmail: String? {
    guard case .string(let date) = self["verified"], !date.trimmed.isEmpty,
      case .string(let email) = self["email"], !email.isEmpty
    else { return nil }
    return email
  }
}

extension API {
  func mailAddresses() async throws -> [JSON] {
    var page = 1
    var result: [JSON] = []
    while true {
      let raw = try await request(
        "GET", root + "/email/routing/addresses",
        query: ["page": String(page), "per_page": "50"])
      let json = try JSON(data: raw)
      guard case .array(let items) = json["result"] else { throw DeckError.unexpected }
      result += items
      let pages = Int(json["result_info"]["total_pages"].string)
      if items.isEmpty || (pages.map { page >= $0 } ?? (items.count < 50)) { return result }
      page += 1
    }
  }
}
