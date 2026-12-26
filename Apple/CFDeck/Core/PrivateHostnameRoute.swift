import Foundation

enum NetworkList {
  static func read(api: API, path: String, query: [String: String] = [:]) async throws -> [JSON] {
    var page = 1
    var rows: [JSON] = []
    var seen = Set<String>()
    while true {
      var params = query
      params["page"] = String(page)
      params["per_page"] = "100"
      let response = try JSON(data: await api.request("GET", path, query: params))
      guard case .array(let items) = response["result"],
        items.allSatisfy({ !$0["id"].string.isEmpty && seen.insert($0["id"].string).inserted })
      else { throw DeckError.unexpected }
      rows += items
      let info = response["result_info"]
      let size = Int(info["per_page"].string) ?? 100
      if items.isEmpty || Int(info["total_pages"].string).map({ page >= $0 }) == true
        || Int(info["total_count"].string).map({ page * max(size, 1) >= $0 }) == true
        || (info["total_pages"] == .null && info["total_count"] == .null && items.count < size)
      {
        return rows
      }
      page += 1
    }
  }
}

struct PrivateHostnameRoute {
  let original: JSON?
  var hostname = ""
  var tunnelID = ""
  var matchType = "suffix"
  var comment = ""
  init(original: JSON?) {
    self.original = original
    guard let original else { return }
    hostname = original["hostname"].string
    tunnelID = original["tunnel_id"].string
    matchType = original["match_type"].string.isEmpty ? "suffix" : original["match_type"].string
    comment = original["comment"].string
  }
  func body() throws -> JSON {
    var name = hostname.trimmed.lowercased()
    if name.hasSuffix(".") { name.removeLast() }
    guard !name.isEmpty, name.utf8.count <= 253, !name.contains("*"),
      name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
        label.range(of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#, options: .regularExpression)
          != nil
      }), ["suffix", "exact"].contains(matchType), UUID(uuidString: tunnelID.trimmed) != nil
    else {
      throw DeckError(
        "请填写有效主机名、选择匹配方式和目标隧道。国际化名称请用 Punycode",
        "Enter a valid hostname and choose its match type and tunnel. Use Punycode for internationalized names."
      )
    }
    return [
      "hostname": .string(name), "tunnel_id": .string(tunnelID.trimmed),
      "match_type": .string(matchType), "comment": .string(comment),
    ]
  }
  static func matches(_ current: JSON, _ original: JSON) -> Bool {
    guard !original["id"].string.isEmpty, current["id"] == original["id"] else { return false }
    for field in ["hostname", "tunnel_id", "comment", "deleted_at", "created_at"] {
      if field == "comment" {
        if current[field].string != original[field].string { return false }
      } else if current[field] != original[field] {
        return false
      }
    }
    let before = original["match_type"].string.isEmpty ? "suffix" : original["match_type"].string
    let after = current["match_type"].string.isEmpty ? "suffix" : current["match_type"].string
    return before == after
  }
  func save(api: API) async throws -> (JSON, Bool) {
    guard api.allowWrites else { throw DeckError.denied }
    let payload = try body()
    let tunnel = try await api.json("GET", api.root + "/cfd_tunnel/" + tunnelID.trimmed.segment)
    guard tunnel["id"].string == tunnelID.trimmed, tunnel["deleted_at"] == .null else {
      throw DeckError.conflict
    }
    let base = api.root + "/zerotrust/routes/hostname"
    var path = base
    if let original {
      guard !original["id"].string.isEmpty else { throw DeckError.unexpected }
      path += "/" + original["id"].string.segment
      guard Self.matches(try await api.json("GET", path), original) else {
        throw DeckError.conflict
      }
    }
    let saved = try await api.json(original == nil ? "POST" : "PATCH", path, body: payload)
    let identifier = original?["id"].string ?? saved["id"].string
    guard !identifier.isEmpty else { return (saved, false) }
    do {
      let current = try await api.json("GET", base + "/" + identifier.segment)
      let matches =
        current["id"].string == identifier
        && payload.fields.allSatisfy { current[$0.key] == $0.value }
      return (current, matches)
    } catch { return (saved, false) }
  }
  static func remove(api: API, original: JSON) async throws {
    guard api.allowWrites, !original["id"].string.isEmpty else { throw DeckError.denied }
    let path = api.root + "/zerotrust/routes/hostname/" + original["id"].string.segment
    let current = try await api.json("GET", path)
    guard matches(current, original), current["deleted_at"] == .null else {
      throw DeckError.conflict
    }
    _ = try await api.json("DELETE", path)
  }
}
