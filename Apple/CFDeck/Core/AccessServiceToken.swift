import Foundation

struct AccessServiceTokenDraft {
  let original: JSON?
  var name = ""
  var duration = "8760h"
  var enabled = true
  var tags = "{}"
  init(original: JSON?) {
    self.original = original
    guard let original else { return }
    name = original["name"].string
    duration = original["duration"].string.isEmpty ? "8760h" : original["duration"].string
    enabled = original["enabled"] != .bool(false)
    tags = original["tags"] == .null ? "{}" : original["tags"].pretty
  }
  func body() throws -> JSON {
    guard !name.trimmed.isEmpty else { throw DeckError("请输入服务令牌名称", "Enter a service token name.") }
    let expiry = duration.trimmed
    guard
      expiry == "forever"
        || expiry.range(
          of: #"^(?:[0-9]+(?:\.[0-9]+)?(?:ns|us|µs|ms|s|m|h))+$"#, options: .regularExpression)
          != nil
    else {
      throw DeckError("有效期可填 24h、8760h 或 forever", "Use a duration such as 24h, 8760h or forever.")
    }
    let tagValues: JSON
    do { tagValues = try JSON(data: Data(tags.utf8)) } catch {
      throw DeckError(
        "标签应为 JSON 对象，值用字符串或 null", "Tags must be a JSON object with string or null values.")
    }
    guard case .object(let fields) = tagValues,
      fields.values.allSatisfy({
        if case .string = $0 { return true }
        return $0 == .null
      })
    else {
      throw DeckError(
        "标签应为 JSON 对象，值用字符串或 null", "Tags must be a JSON object with string or null values.")
    }
    var body: JSON = [
      "name": .string(name.trimmed), "duration": .string(expiry), "enabled": .bool(enabled),
      "tags": tagValues,
    ]
    // 保留版本，避免名称修改意外触发密钥轮换。
    for key in ["client_secret_version", "previous_client_secret_expires_at"] {
      if let original, original[key] != .null { body[key] = original[key] }
    }
    return body
  }
  func save(api: API) async throws -> (JSON, Bool) {
    guard api.allowWrites else { throw DeckError.denied }
    let payload = try body()
    var path = api.root + "/access/service_tokens"
    if let original {
      guard !original["id"].string.isEmpty else { throw DeckError.unexpected }
      path += "/" + original["id"].string.segment
      guard AccessServiceTokenService.matches(try await api.json("GET", path), original) else {
        throw DeckError.conflict
      }
    }
    let saved = try await api.json(original == nil ? "POST" : "PUT", path, body: payload)
    let identifier = original?["id"].string ?? saved["id"].string
    guard !identifier.isEmpty else { return (saved, false) }
    do {
      let current = try await api.json(
        "GET", api.root + "/access/service_tokens/" + identifier.segment)
      let verified =
        current["id"].string == identifier
        && ["name", "duration", "enabled", "tags"].allSatisfy { current[$0] == payload[$0] }
      return (saved, verified)
    } catch { return (saved, false) }
  }
}

struct AccessServiceTokenService {
  let api: API
  var path: String { api.root + "/access/service_tokens" }
  func list() async throws -> [JSON] { try await NetworkList.read(api: api, path: path) }
  static func matches(_ current: JSON, _ original: JSON) -> Bool {
    guard !original["id"].string.isEmpty, current["id"] == original["id"] else { return false }
    return [
      "name", "duration", "enabled", "tags", "client_id", "created_at", "updated_at", "expires_at",
      "client_secret_version", "previous_client_secret_expires_at", "leak_reported_at",
    ].allSatisfy { current[$0] == original[$0] }
  }
  func perform(_ action: String, original: JSON) async throws -> JSON {
    guard api.allowWrites, ["delete", "rotate", "refresh"].contains(action),
      !original["id"].string.isEmpty
    else { throw DeckError.denied }
    let target = path + "/" + original["id"].string.segment
    let latest = try await api.json("GET", target)
    guard Self.matches(latest, original) else { throw DeckError.conflict }
    if action == "delete" { return try await api.json("DELETE", target) }
    // 轮换接口默认立即停用旧密钥。此副作用在确认框中明确显示。
    return try await api.json("POST", target + "/" + action)
  }
}
