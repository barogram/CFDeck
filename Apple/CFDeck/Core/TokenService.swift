import Foundation

struct TokenService {
  let api: API
  let owner: TokenOwner
  var path: String { (owner == .account ? api.root : "/user") + "/tokens" }

  func list(page: Int) async throws -> (rows: [JSON], more: Bool) {
    let raw = try await api.request(
      "GET", path,
      query: ["page": String(page), "per_page": "50", "include_expired": "true"])
    let json = try JSON(data: raw)
    guard case .array(let rows) = json["result"],
      rows.allSatisfy({ TokenPolicy.validID($0["id"].string) })
    else { throw DeckError.unexpected }
    let more =
      Int(json["result_info"]["total_pages"].string).map { page < $0 }
      ?? (rows.count == 50)
    return (rows, more)
  }

  func permissions() async throws -> [PermissionGroup] {
    let rows = try await api.json("GET", path + "/permission_groups")
    let groups = rows.items.compactMap(PermissionGroup.init)
    guard !groups.isEmpty else { throw DeckError.unexpected }
    return groups.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  func detail(_ id: String) async throws -> JSON {
    guard TokenPolicy.validID(id) else { throw DeckError.unexpected }
    let row = try await api.json("GET", path + "/" + id)
    guard row["id"].string == id, !row["name"].string.isEmpty, !row["policies"].items.isEmpty
    else { throw DeckError.unexpected }
    return row
  }

  // 不使用 last_used_on 判定冲突，单纯调用令牌也会改变它。
  private func checkedPath(_ original: JSON) async throws -> String {
    guard api.allowWrites else { throw DeckError.denied }
    let id = original["id"].string
    let current = try await api.verify()
    guard TokenPolicy.validID(current), current != id else {
      throw DeckError(
        "请换用另一枚管理令牌以免中断当前连接",
        "Use a different management token to keep this connection active.")
    }
    let latest = try await detail(id)
    let keys = [
      "modified_on", "name", "status", "policies", "condition", "not_before", "expires_on",
    ]
    guard keys.allSatisfy({ latest[$0] == original[$0] }) else { throw DeckError.conflict }
    return path + "/" + id
  }

  private func oneTimeValue(_ value: JSON) throws -> String {
    guard case .string(let secret) = value, !secret.isEmpty else {
      throw DeckError(
        "请求已提交，但未收到密钥。请先刷新令牌列表，避免重复创建",
        "Request submitted without a secret. Refresh the token list before retrying.")
    }
    return secret
  }

  func create(_ draft: TokenDraft, groups: [PermissionGroup]) async throws -> String {
    guard api.allowWrites else { throw DeckError.denied }
    let body = try draft.payload(owner: owner, accountID: api.accountID, groups: groups)
    let result = try await api.json("POST", path, body: body)
    return try oneTimeValue(result["value"])
  }

  func roll(_ original: JSON) async throws -> String {
    let target = try await checkedPath(original)
    let result = try await api.json("PUT", target + "/value")
    return try oneTimeValue(result)
  }

  func update(_ original: JSON, draft: TokenDraft, groups: [PermissionGroup]) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    var body = try draft.payload(owner: owner, accountID: api.accountID, groups: groups)
    guard ["active", "disabled"].contains(original["status"].string) else {
      throw TokenPolicy.unsupported
    }
    body["status"] = original["status"]
    let target = try await checkedPath(original)
    let result = try await api.json("PUT", target, body: body)
    guard result["id"] == original["id"], result["name"] == body["name"] else {
      throw DeckError.unexpected
    }
  }

  func setEnabled(_ original: JSON, enabled: Bool) async throws {
    guard original["status"].string == (enabled ? "disabled" : "active") else {
      throw DeckError.conflict
    }
    let target = try await checkedPath(original)
    // PUT 要求提交全部策略。只改状态时原样保留资源限制、有效期和所有拒绝规则。
    var body = JSON.object(
      original.fields.filter {
        ["name", "policies", "condition", "not_before", "expires_on"].contains($0.key)
          && $0.value != .null
      })
    body["status"] = enabled ? "active" : "disabled"
    let result = try await api.json("PUT", target, body: body)
    guard result["id"] == original["id"], result["status"] == body["status"] else {
      throw DeckError.unexpected
    }
  }

  func revoke(_ original: JSON, confirmation: String) async throws {
    guard !confirmation.isEmpty, confirmation == original["name"].string else {
      throw DeckError("请输入完整的令牌名称", "Type the full token name.")
    }
    let target = try await checkedPath(original)
    let result = try await api.json("DELETE", target)
    guard result["id"] == original["id"] else { throw DeckError.unexpected }
  }
}
