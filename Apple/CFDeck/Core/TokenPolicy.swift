import Foundation

enum TokenOwner: String, CaseIterable {
  case account, user
  var product: Product { self == .account ? .accountTokens : .userTokens }
}

enum PermissionScope: String, CaseIterable {
  case account = "com.cloudflare.api.account"
  case zone = "com.cloudflare.api.account.zone"
  case user = "com.cloudflare.api.user"
}

struct PermissionGroup: Identifiable, Hashable {
  let id, name, category: String
  let scopes: Set<PermissionScope>
  let selectable: Bool

  init?(_ row: JSON) {
    id = row["id"].string
    name = row["name"].string
    category = row["category"].string
    scopes = Set(row["scopes"].items.compactMap { PermissionScope(rawValue: $0.string) })
    selectable = row["is_selectable"] == .bool(true)
    guard !id.isEmpty, !name.isEmpty, !scopes.isEmpty else { return nil }
  }
}

struct TokenPolicy: Identifiable, Equatable {
  enum Target: String { case selected, accountZones, everywhere }
  var id = UUID()
  var scope: PermissionScope
  var target: Target = .selected
  var resources: Set<String> = []
  var permissions: Set<String> = []
  var deny = false

  static func validID(_ value: String) -> Bool {
    value.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil
  }

  static let unsupported = DeckError(
    "此令牌含专用资源或未知策略，请在 Cloudflare 控制台修改",
    "This token has a specialized resource or policy. Edit it in Cloudflare.")

  // 只转换能无损还原的策略，防止把单一资源误改成整个账户。
  static func decode(_ row: JSON, accountID: String) throws -> TokenPolicy {
    let map = row["resources"].fields
    guard let key = map.keys.first,
      ["allow", "deny"].contains(row["effect"].string),
      !row["permission_groups"].items.isEmpty
    else { throw unsupported }
    let scope: PermissionScope
    let mode: Target
    var ids = Set<String>()
    if map.count == 1, key == PermissionScope.account.rawValue + "." + accountID,
      map[key] == .object([PermissionScope.zone.rawValue + ".*": "*"])
    {
      scope = .zone
      mode = .accountZones
    } else {
      guard let dot = key.lastIndex(of: "."),
        let match = PermissionScope(rawValue: String(key[..<dot]))
      else { throw unsupported }
      scope = match
      let prefix = scope.rawValue + "."
      if key == prefix + "*", map.count == 1, map[key] == "*", scope != .user {
        mode = .everywhere
      } else {
        mode = .selected
        for (name, value) in map {
          let id = String(name.dropFirst(prefix.count))
          guard name.hasPrefix(prefix), value == "*", validID(id) else { throw unsupported }
          ids.insert(id)
        }
      }
    }
    let groups = Set(row["permission_groups"].items.map { $0["id"].string })
    guard !groups.contains("") else { throw unsupported }
    return TokenPolicy(
      scope: scope, target: mode, resources: ids, permissions: groups,
      deny: row["effect"].string == "deny")
  }

  func payload(owner: TokenOwner, accountID: String, groups: [PermissionGroup]) throws -> JSON {
    let available = Set(groups.filter { $0.selectable && $0.scopes.contains(scope) }.map(\.id))
    guard !permissions.isEmpty, permissions.isSubset(of: available) else {
      throw DeckError("请选择可用的权限组", "Select available permissions for this scope.")
    }
    guard owner == .user || scope != .user else { throw Self.unsupported }
    var map = [String: JSON]()
    switch target {
    case .everywhere:
      guard owner == .user, scope != .user else { throw Self.unsupported }
      map[scope.rawValue + ".*"] = "*"
    case .accountZones:
      guard scope == .zone, Self.validID(accountID) else { throw Self.unsupported }
      map[PermissionScope.account.rawValue + "." + accountID] =
        .object([PermissionScope.zone.rawValue + ".*": "*"])
    case .selected:
      guard !resources.isEmpty, resources.allSatisfy(Self.validID),
        scope != .user || resources.count == 1,
        owner != .account || scope != .account || resources == [accountID]
      else { throw DeckError("请选择有效的资源范围", "Choose valid resources for this scope.") }
      for id in resources { map[scope.rawValue + "." + id] = "*" }
    }
    return [
      "effect": deny ? "deny" : "allow", "resources": .object(map),
      "permission_groups": .array(permissions.sorted().map { ["id": .string($0)] }),
    ]
  }
}

struct TokenDraft {
  var name = ""
  var policies = [TokenPolicy]()
  var starts: Date?
  var expires: Date?
  var includeIPs = ""
  var excludeIPs = ""
  private var ipKey = "request_ip"

  init() {}

  init(snapshot: JSON, accountID: String) throws {
    let formatter = ISO8601DateFormatter()
    func date(_ value: JSON) throws -> Date? {
      if value == .null { return nil }
      if let date = formatter.date(from: value.string) { return date }
      let fractional = ISO8601DateFormatter()
      fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      guard let date = fractional.date(from: value.string) else { throw TokenPolicy.unsupported }
      return date
    }
    name = snapshot["name"].string
    policies = try snapshot["policies"].items.map {
      try TokenPolicy.decode($0, accountID: accountID)
    }
    guard !policies.isEmpty else { throw TokenPolicy.unsupported }
    starts = try date(snapshot["not_before"])
    expires = try date(snapshot["expires_on"])
    let condition = snapshot["condition"]
    if condition == .null || condition == .object([:]) { return }
    if condition.fields["request.ip"] != nil { ipKey = "request.ip" }
    guard condition.fields.count == 1, case .object(let rules) = condition[ipKey],
      Set(rules.keys).isSubset(of: ["in", "not_in"])
    else { throw TokenPolicy.unsupported }
    func lines(_ key: String) throws -> String {
      guard let value = rules[key], value != .null else { return "" }
      guard case .array(let rows) = value, rows.allSatisfy({ !$0.string.isEmpty }) else {
        throw TokenPolicy.unsupported
      }
      return rows.map(\.string).joined(separator: "\n")
    }
    includeIPs = try lines("in")
    excludeIPs = try lines("not_in")
  }

  private static func cidrs(_ list: String) throws -> [JSON] {
    try list.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map { entry in
      let parts = entry.split(separator: "/", omittingEmptySubsequences: false)
      var v4 = in_addr()
      var v6 = in6_addr()
      guard parts.count == 2, let prefix = Int(parts[1]), prefix >= 0,
        !entry.contains("\0"),
        (inet_pton(AF_INET, String(parts[0]), &v4) == 1 && prefix <= 32)
          || (inet_pton(AF_INET6, String(parts[0]), &v6) == 1 && prefix <= 128)
      else { throw DeckError("请填写有效的 IPv4 或 IPv6 CIDR 网段", "Enter IPv4 or IPv6 CIDR ranges.") }
      return .string(String(entry))
    }
  }

  func payload(owner: TokenOwner, accountID: String, groups: [PermissionGroup], now: Date = Date())
    throws -> JSON
  {
    guard (1...120).contains(name.trimmed.count) else {
      throw DeckError("名称需为 1 到 120 个字符", "Use a name of 1 to 120 characters.")
    }
    guard policies.contains(where: { !$0.deny }) else {
      throw DeckError("至少添加一条允许策略", "Add at least one allow policy.")
    }
    let rows = try policies.map {
      try $0.payload(owner: owner, accountID: accountID, groups: groups)
    }
    var body: JSON = ["name": .string(name.trimmed), "policies": .array(rows)]
    let formatter = ISO8601DateFormatter()
    if let starts { body["not_before"] = .string(formatter.string(from: starts)) }
    if let expires {
      guard expires > now, expires > (starts ?? .distantPast) else {
        throw DeckError(
          "到期时间需晚于当前时间和生效时间", "Expiration must follow the start time and be in the future.")
      }
      body["expires_on"] = .string(formatter.string(from: expires))
    }
    let allowed = try Self.cidrs(includeIPs)
    let denied = try Self.cidrs(excludeIPs)
    var ips = [String: JSON]()
    if !allowed.isEmpty { ips["in"] = .array(allowed) }
    if !denied.isEmpty { ips["not_in"] = .array(denied) }
    if !ips.isEmpty { body["condition"] = .object([ipKey: .object(ips)]) }
    return body
  }
}
