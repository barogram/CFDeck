import Foundation

enum JSON: Codable, Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByDictionaryLiteral,
  ExpressibleByArrayLiteral
{
  case string(String)
  case number(Decimal)
  case bool(Bool)
  case array([JSON])
  case object([String: JSON])
  case null

  init(stringLiteral value: String) { self = .string(value) }
  init(dictionaryLiteral elements: (String, JSON)...) {
    self = .object(Dictionary(uniqueKeysWithValues: elements))
  }
  init(arrayLiteral elements: JSON...) { self = .array(elements) }
  init(data: Data) throws { self = try JSONDecoder().decode(JSON.self, from: data) }
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .null
    } else if let v = try? c.decode(String.self) {
      self = .string(v)
    } else if let v = try? c.decode(Bool.self) {
      self = .bool(v)
    } else if let v = try? c.decode(Decimal.self) {
      self = .number(v)
    } else if let v = try? c.decode([JSON].self) {
      self = .array(v)
    } else {
      self = .object(try c.decode([String: JSON].self))
    }
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let v): try c.encode(v)
    case .string(let v): try c.encode(v)
    case .number(let v): try c.encode(v)
    case .array(let v): try c.encode(v)
    case .object(let v): try c.encode(v)
    }
  }
  var fields: [String: JSON] {
    if case .object(let v) = self { return v }
    return [:]
  }
  var items: [JSON] {
    if case .array(let v) = self { return v }
    return []
  }
  var string: String {
    switch self {
    case .string(let s): return s
    case .number(let n): return NSDecimalNumber(decimal: n).stringValue
    case .bool(let b): return b ? "true" : "false"
    default: return ""
    }
  }
  var pretty: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(self) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
  var display: String { string.isEmpty && self != .null ? pretty : string }
  subscript(_ key: String) -> JSON {
    get { fields[key] ?? .null }
    set {
      var dict = fields
      dict[key] = newValue
      self = .object(dict)
    }
  }
  func first(_ keys: String...) -> String {
    keys.lazy.map { self[$0].string }.first { !$0.isEmpty } ?? ""
  }
  var redacted: JSON {
    switch self {
    case .object(let values):
      var safe = [String: JSON]()
      for (key, value) in values {
        let hidden = [
          "password", "secret", "token", "private_key", "authorization", "env_vars", "origin_key",
          "request_body", "response_body", "api_key", "access_key", "certificate",
        ].contains { key.lowercased().contains($0) }
        safe[key] =
          hidden && !["tokens_in", "tokens_out", "totalTokens"].contains(key)
          ? "••••" : value.redacted
      }
      return .object(safe)
    case .array(let rows): return .array(rows.map(\.redacted))
    default: return self
    }
  }
}

extension API {
  func json(_ method: String, _ path: String, query: [String: String] = [:], body: JSON? = nil)
    async throws -> JSON
  {
    let bytes = try await request(
      method, path, query: query, body: try body.map { try JSONEncoder().encode($0) })
    if bytes.isEmpty && method != "GET" { return .null }
    let response = try JSON(data: bytes)
    guard let result = response.fields["result"] ?? response.fields["data"] else {
      if method != "GET", response["success"] == .bool(true) { return .null }
      throw DeckError.unexpected
    }
    return result
  }

  func analyticsViewer(_ query: String, variables: JSON) async throws -> JSON {
    let body: JSON = ["query": .string(query), "variables": variables]
    let req = try build("POST", "/graphql", body: JSONEncoder().encode(body), analytics: true)
    let response = try JSON(data: await send(req))
    return response["data"]["viewer"]
  }

  func analytics(_ query: String, variables: JSON) async throws -> JSON {
    let viewer = try await analyticsViewer(query, variables: variables)
    let values = viewer["accounts"].items
    guard values.count == 1 else { throw DeckError.unexpected }
    return values[0]
  }
}
