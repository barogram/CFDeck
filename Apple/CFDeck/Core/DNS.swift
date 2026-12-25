import Foundation

struct DNSRecord: Codable, Identifiable, Hashable, Sendable {
  let id: String
  var type: String
  var name: String
  var content: String?
  var ttl: Int
  var proxied: Bool?
  var proxiable: Bool?
  var priority: Int?
  var comment: String?
  var tags: [String]?
  var modified_on: String?
  var data: [String: DNSValue]?

  var proxyStatus: Bool? {
    proxied ?? (proxiable == false ? false : nil)
  }
}
enum DNSValue: Codable, Hashable, Sendable {
  case string(String)
  case number(Int)
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if let value = try? c.decode(Int.self) {
      self = .number(value)
    } else {
      self = .string(try c.decode(String.self))
    }
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .string(let v): try c.encode(v)
    case .number(let v): try c.encode(v)
    }
  }
}
struct DNSEnvelope<T: Decodable>: Decodable {
  let result: T
  let result_info: DNSPage?
}
struct DNSPage: Decodable { let total_pages: Int? }
struct DNSHit: Identifiable {
  var id: String { zone.id + record.id }
  let zone: Zone
  let record: DNSRecord
}
struct DNSError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}
enum DNSRules {
  static let types = [
    "A", "AAAA", "CNAME", "TXT", "MX", "NS", "CAA", "SRV", "HTTPS", "SVCB", "PTR",
  ]
  static func owner(_ value: String, zone: String) throws -> String {
    let clean = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let root = zone.lowercased()
    var name = clean
    if name.hasSuffix(".") { name.removeLast() }
    if name == "@" { return root }
    if name != root && !name.hasSuffix("." + root) {
      guard !clean.contains(".") else {
        throw DNSError(message: "记录名称不属于当前域名 / Name is outside this domain")
      }
      name += "." + root
    }
    guard name.count <= 253, !clean.isEmpty,
      name.split(separator: ".", omittingEmptySubsequences: false).enumerated().allSatisfy({
        index, label in
        (index == 0 && label == "*")
          || (label.count <= 63
            && label.range(of: "^[a-z0-9_](?:[a-z0-9_-]*[a-z0-9_])?$", options: .regularExpression)
              != nil)
      })
    else { throw DNSError(message: "记录名称无效 / Invalid record name") }
    return name
  }
  static func payload(
    type: String, name: String, content: String, ttl: Int, proxied: Bool, priority: Int,
    comment: String, tags: String, structured: String, zone: String
  ) throws -> Data {
    guard ttl == 1 || (30...86400).contains(ttl) else {
      throw DNSError(message: "TTL 应为 1 或 30–86400 / Invalid TTL")
    }
    var result: [String: Any] = [
      "type": type, "name": try owner(name, zone: zone), "ttl": proxied ? 1 : ttl,
      "comment": comment, "tags": tags.split(separator: "\n").map(String.init),
    ]
    if ["A", "AAAA", "CNAME"].contains(type) { result["proxied"] = proxied }
    if ["CAA", "SRV", "HTTPS", "SVCB"].contains(type) {
      guard let raw = structured.data(using: .utf8),
        let object = try JSONSerialization.jsonObject(with: raw) as? [String: Any]
      else {
        throw DNSError(message: "请填写有效的记录 data JSON / Invalid record data JSON")
      }
      result["data"] = object
    } else {
      guard !content.isEmpty else { throw DNSError(message: "请输入记录内容 / Enter record content") }
      result["content"] = content
    }
    if type == "MX" {
      guard (0...65535).contains(priority) else {
        throw DNSError(message: "MX 优先级无效 / Invalid MX priority")
      }
      result["priority"] = priority
    }
    return try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
  }
}
