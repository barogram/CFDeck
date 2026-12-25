import Foundation

func bucketFingerprint(_ rules: [[String: Any]]) throws -> Data {
  // R2 可能省略 CORS 的空可选数组，或按其他顺序返回请求头和方法。
  let normalized = rules.map { rule -> [String: Any] in
    guard var allowed = rule["allowed"] as? [String: Any] else { return rule }
    var result = rule
    for field in ["origins", "methods", "headers"] {
      if let values = allowed[field] as? [String] { allowed[field] = values.sorted() }
    }
    if (allowed["headers"] as? [String])?.isEmpty == true { allowed.removeValue(forKey: "headers") }
    if let values = rule["exposeHeaders"] as? [String] {
      if values.isEmpty {
        result.removeValue(forKey: "exposeHeaders")
      } else {
        result["exposeHeaders"] = values.sorted()
      }
    }
    result["allowed"] = allowed
    return result
  }
  return try JSONSerialization.data(withJSONObject: normalized, options: .sortedKeys)
}
func bucketRules(_ api: API, _ path: String) async throws -> [[String: Any]] {
  let data: Data
  do { data = try await api.request("GET", path) } catch let issue as DeckError
    where issue.status == 404 && path.hasSuffix("/cors")
  {
    _ = try await api.request("GET", String(path.dropLast(5)))
    return []
  }
  guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let result = (json["result"] ?? json) as? [String: Any]
  else { throw DeckError.unexpected }
  if result.isEmpty { return [] }
  guard let rules = result["rules"] as? [[String: Any]] else { throw DeckError.unexpected }
  return rules
}
func bucketSave(
  _ api: API, _ path: String, kind: String, expected: Data, next: [[String: Any]], english: Bool
) async throws {
  guard ["cors", "lifecycle"].contains(kind), path.hasSuffix("/" + kind) else {
    throw DeckError.conflict
  }
  guard api.allowWrites else {
    throw NSError(
      domain: "CFDeck", code: 403,
      userInfo: [
        NSLocalizedDescriptionKey: english ? "Enable changes in account settings" : "请先在账户设置中允许修改"
      ])
  }
  let current = try await bucketRules(api, path)
  guard try bucketFingerprint(current) == expected else {
    throw NSError(
      domain: "CFDeck", code: 409,
      userInfo: [
        NSLocalizedDescriptionKey: english
          ? "Policy changed. Refresh and review again." : "策略已发生变化，请刷新后重新核对"
      ])
  }
  if kind == "cors" && next.isEmpty {
    _ = try await api.request("DELETE", path)
  } else {
    _ = try await api.request(
      "PUT", path, body: try JSONSerialization.data(withJSONObject: ["rules": next]))
  }
  let observed = try await bucketRules(api, path)
  guard try bucketFingerprint(observed) == bucketFingerprint(next) else {
    throw NSError(
      domain: "CFDeck", code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: english
          ? "Change not confirmed. Refresh before retrying." : "尚未确认修改成功，请刷新后再决定是否重试"
      ])
  }
}
