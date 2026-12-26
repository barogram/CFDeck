import Foundation

struct IntegrationPayload {
  static func prepare(fields: [String], values: [String: String], path: String, method: String)
    throws
    -> (path: String, body: [String: Any])
  {
    var body: [String: Any] = [:]
    var target = path
    for key in fields {
      let value = (values[key] ?? "").trimmed
      if key == "scheduled_at" && value.isEmpty && path == "/emails" { continue }
      if key == "subdomain" && value.isEmpty {
        body[key] = ""
        continue
      }
      guard !value.isEmpty || ["routes", "tags"].contains(key) else {
        throw DeckError("请填写完整字段", "Complete all fields.")
      }
      if target.contains("{\(key)}") {
        target = target.replacingOccurrences(of: "{\(key)}", with: value.segment)
        continue
      }
      switch key {
      case "port", "siteId":
        guard let number = Int(value), number > 0, key != "port" || number <= 65535 else {
          throw DeckError(
            key == "port" ? "端口需为 1 至 65535" : "站点 ID 需为正整数",
            key == "port" ? "Use a port from 1 to 65535." : "Enter a positive site ID.")
        }
        body[key] = number
      case "to", "routes", "tags":
        let lines = value.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        guard key != "tags" || lines.allSatisfy({ $0.hasPrefix("tag:") && $0.count > 4 }) else {
          throw DeckError("每个标签需以 tag: 开头", "Each tag must start with tag:.")
        }
        body[key] = lines
      case "enabled", "authorized":
        guard value == "true" || value == "false" else {
          throw DeckError("请选择启用或停用", "Choose enabled or disabled.")
        }
        body[key] = value == "true"
      case "method":
        guard ["http", "https", "h2c"].contains(value) else {
          throw DeckError("后端协议需为 http、https 或 h2c", "Use http, https or h2c for the backend.")
        }
        body[key] = value
      default:
        body[key] = value
      }
    }
    guard !target.contains("{"), !target.contains("}") else { throw DeckError.unexpected }
    if method == "PUT", path.hasPrefix("/org/"), path.hasSuffix("/public-resource") {
      body["mode"] = "http"
    }
    return (target, body)
  }

  static let targetKeys: Set<String> = [
    "targetId", "id", "resourceId", "siteId", "ip", "mode", "method", "port", "enabled",
    "hcEnabled", "hcPath", "hcScheme", "hcMode", "hcHostname", "hcPort", "hcInterval",
    "hcUnhealthyInterval", "hcTimeout", "hcHeaders", "hcFollowRedirects", "hcMethod",
    "hcStatus", "hcTlsServerName", "hcHealthyThreshold", "hcUnhealthyThreshold", "path",
    "pathMatchType", "rewritePath", "rewritePathType", "priority",
  ]

  static func targetUpdate(
    _ proposed: [String: Any], expected: [String: Any], current: [String: Any],
    id: String, resource: String?
  ) throws -> [String: Any] {
    guard String(describing: current["targetId"] ?? current["id"] ?? "") == id,
      String(describing: expected["targetId"] ?? expected["id"] ?? "") == id,
      resource.map({ String(describing: current["resourceId"] ?? "") == $0 }) ?? true,
      NSDictionary(dictionary: current.filter { targetKeys.contains($0.key) })
        .isEqual(to: expected.filter { targetKeys.contains($0.key) })
    else { throw DeckError.conflict }
    var result = proposed.filter { key, value in
      guard !["targetId", "id", "resourceId"].contains(key), targetKeys.contains(key) else {
        return false
      }
      return !NSDictionary(dictionary: [key: value]).isEqual(to: [key: current[key] ?? NSNull()])
    }
    guard !result.isEmpty else {
      throw DeckError("没有需要保存的修改", "No changes to save.")
    }
    // 目标更新端点要求这两个字段；其他后台设置由服务器保留。
    for key in ["siteId", "ip"] {
      guard let value = proposed[key] ?? current[key], !(value is NSNull) else {
        throw DeckError.unexpected
      }
      result[key] = value
    }
    return result
  }

  static func observed(
    _ actual: [String: Any], matches expected: [String: Any], deviceName: Bool = false
  ) -> Bool {
    expected.allSatisfy { key, wanted in
      let value: Any?
      if key == "name" {
        value = actual["givenName"] ?? actual["name"]
      } else if key == "routes" {
        value = actual["enabledRoutes"] ?? actual["approvedRoutes"] ?? actual["approved_routes"]
      } else {
        value = actual[key]
      }
      if deviceName && key == "name", let a = value as? String, let b = wanted as? String {
        let received = a.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let requested = b.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return received == requested
          || (!requested.contains(".")
            && received.split(separator: ".").first.map(String.init) == requested)
      }
      if let a = value as? [String], let b = wanted as? [String] { return Set(a) == Set(b) }
      if key == "scheduled_at", let a = value as? String, let b = wanted as? String {
        func date(_ text: String) -> Date? {
          let parser = ISO8601DateFormatter()
          parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
          return parser.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        }
        if let a = date(a), let b = date(b) { return a == b }
      }
      return NSDictionary(dictionary: [key: value ?? NSNull()]).isEqual(to: [key: wanted])
    }
  }

}
