import Foundation

struct TunnelObjectChange {
  static func body(_ input: JSON, network: Bool, defaultID: String?) throws -> JSON {
    var result = input
    if !network && result["virtual_network_id"] == .string("") {
      guard let defaultID, UUID(uuidString: defaultID) != nil else {
        throw DeckError(
          "无法确定默认虚拟网络，请刷新后重试",
          "The default virtual network could not be determined. Refresh and try again.")
      }
      result["virtual_network_id"] = .string(defaultID)
    }
    return result
  }

  static func save(api: API, path: String, network: Bool, original: JSON?, input: JSON) async throws
    -> (JSON, Bool)
  {
    guard api.allowWrites else { throw DeckError.denied }
    var defaultID: String?
    if !network && input["virtual_network_id"] == .string("") {
      let networks = try await NetworkList.read(
        api: api, path: api.root + "/teamnet/virtual_networks", query: ["is_deleted": "false"])
      let defaults = networks.filter {
        $0["is_default_network"] == .bool(true) && $0["deleted_at"] == .null
      }
      guard defaults.count == 1 else { throw DeckError.unexpected }
      defaultID = defaults[0]["id"].string
    }
    let payload = try body(input, network: network, defaultID: defaultID)
    var target = path
    if let original {
      guard !original["id"].string.isEmpty else { throw DeckError.unexpected }
      target += "/" + original["id"].string.segment
      guard TunnelRevision.matches(try await api.json("GET", target), original, network: network)
      else {
        throw DeckError.conflict
      }
    }
    let saved = try await api.json(original == nil ? "POST" : "PATCH", target, body: payload)
    let id = original?["id"].string ?? saved["id"].string
    guard !id.isEmpty else { return (saved, false) }
    do {
      let current = try await api.json("GET", path + "/" + id.segment)
      let verified =
        current["id"].string == id
        && payload.fields.allSatisfy { key, value in
          if key == "comment" { return current[key].string == value.string }
          return current[key] == value
        }
      return (current, verified)
    } catch { return (saved, false) }
  }
}
