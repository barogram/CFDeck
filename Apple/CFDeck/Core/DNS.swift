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
  case decimal(Decimal)
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if let value = try? c.decode(Int.self) {
      self = .number(value)
    } else if let value = try? c.decode(Decimal.self) {
      self = .decimal(value)
    } else {
      self = .string(try c.decode(String.self))
    }
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .string(let v): try c.encode(v)
    case .number(let v): try c.encode(v)
    case .decimal(let v): try c.encode(v)
    }
  }
}
struct DNSEnvelope<T: Decodable>: Decodable {
  let result: T
  let result_info: DNSPage?
}
struct DNSPage: Decodable {
  let total_pages: Int?
  let total_count: Int?
  let per_page: Int?
}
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
    "CERT", "DNSKEY", "DS", "LOC", "NAPTR", "OPENPGPKEY", "SMIMEA", "SSHFP", "TLSA", "URI",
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
    guard types.contains(type) else {
      throw DNSError(message: "不支持此记录类型 / Unsupported record type")
    }
    guard ttl == 1 || (30...86400).contains(ttl) else {
      throw DNSError(message: "TTL 应为 1 或 30–86400 / Invalid TTL")
    }
    // LOC 经纬度中的秒数必须保留十进制精度，避免经 NSNumber 转成 Double。
    var result: JSON = [
      "type": .string(type), "name": .string(try owner(name, zone: zone)),
      "ttl": .number(Decimal(proxied ? 1 : ttl)), "comment": .string(comment),
      "tags": .array(tags.split(separator: "\n").map { .string(String($0)) }),
    ]
    if ["A", "AAAA", "CNAME"].contains(type) { result["proxied"] = .bool(proxied) }
    if structuredTypes.contains(type) {
      result["data"] = try data(type: type, text: structured)
    } else {
      guard !content.isEmpty else { throw DNSError(message: "请输入记录内容 / Enter record content") }
      result["content"] = .string(content)
    }
    if type == "MX" || type == "URI" {
      guard (0...65535).contains(priority) else {
        throw DNSError(message: "优先级应为 0–65535 / Priority must be 0–65535")
      }
      result["priority"] = .number(Decimal(priority))
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(result)
  }
}

extension DNSRules {
  static let structuredTypes: Set<String> = [
    "CAA", "CERT", "DNSKEY", "DS", "HTTPS", "LOC", "NAPTR", "SMIMEA", "SRV", "SSHFP", "SVCB",
    "TLSA", "URI",
  ]

  static func dataTemplate(type: String) -> String {
    let template: JSON
    switch type {
    case "CAA": template = ["flags": .number(0), "tag": "issue", "value": "letsencrypt.org"]
    case "CERT":
      template = [
        "type": .number(0), "key_tag": .number(0), "algorithm": .number(0), "certificate": "",
      ]
    case "DNSKEY":
      template = [
        "flags": .number(257), "protocol": .number(3), "algorithm": .number(0), "public_key": "",
      ]
    case "DS":
      template = [
        "key_tag": .number(0), "algorithm": .number(0), "digest_type": .number(0), "digest": "",
      ]
    case "HTTPS", "SVCB": template = ["priority": .number(1), "target": ".", "value": ""]
    case "LOC":
      template = [
        "altitude": .number(0), "lat_degrees": .number(0), "lat_direction": "N",
        "lat_minutes": .number(0), "lat_seconds": .number(0),
        "long_degrees": .number(0), "long_direction": "E", "long_minutes": .number(0),
        "long_seconds": .number(0),
        "precision_horz": .number(10000), "precision_vert": .number(10), "size": .number(1),
      ]
    case "NAPTR":
      template = [
        "order": .number(10), "preference": .number(10), "flags": "", "service": "", "regex": "",
        "replacement": ".",
      ]
    case "SMIMEA", "TLSA":
      template = [
        "usage": .number(3), "selector": .number(1), "matching_type": .number(1), "certificate": "",
      ]
    case "SRV":
      template = [
        "priority": .number(0), "weight": .number(0), "port": .number(443),
        "target": "",
      ]
    case "SSHFP": template = ["algorithm": .number(0), "type": .number(0), "fingerprint": ""]
    case "URI": template = ["target": "", "weight": .number(1)]
    default: return "{}"
    }
    return template.pretty
  }

  static func dataGuide(type: String, english: Bool) -> String {
    switch type {
    case "CAA":
      return english
        ? "flags is a number; tag is issue, issuewild or iodef; value is the policy value."
        : "flags 为数值标志；tag 为 issue、issuewild 或 iodef；value 为对应的授权值"
    case "CERT":
      return english
        ? "type, key_tag and algorithm are numbers; certificate contains the encoded certificate."
        : "type（证书类型）、key_tag（密钥标签）、algorithm（算法编号）填数值；certificate 填编码后的证书"
    case "DNSKEY":
      return english
        ? "flags, protocol and algorithm are numbers; public_key contains the Base64 public key."
        : "flags（标志）、protocol（协议）、algorithm（算法编号）填数值；public_key 填 Base64 公钥"
    case "DS":
      return english
        ? "key_tag, algorithm and digest_type are numbers; digest contains the digest."
        : "key_tag（密钥标签）、algorithm（算法编号）、digest_type（摘要类型）填数值；digest 填摘要"
    case "HTTPS", "SVCB":
      return english
        ? "priority is a number; target is a hostname or a dot; value contains service parameters."
        : "priority 为数值优先级；target 为目标主机名或 .；value 填服务参数"
    case "LOC":
      return english
        ? "Use numeric coordinates, altitude and precision. Latitude direction is N/S, longitude direction is E/W. Seconds may be fractional."
        : "经纬度、海拔和精度填数值；lat_direction 为 N/S，long_direction 为 E/W；秒数可含小数"
    case "NAPTR":
      return english
        ? "order and preference are numbers. flags, service, regex and replacement are strings."
        : "order（顺序）与 preference（优先级）填数值；flags、service、regex、replacement 填字符串"
    case "SMIMEA", "TLSA":
      return english
        ? "usage, selector and matching_type are numbers; certificate contains the certificate association data."
        : "usage（用途）、selector（选择器）、matching_type（匹配类型）填数值；certificate 填证书关联数据"
    case "SRV":
      return english
        ? "priority, weight and port are numbers; target is the service hostname. Include _service._protocol in the record name."
        : "priority（优先级）、weight（权重）、port（端口）填数值；target 填服务主机名；记录名称需包含 _服务._协议"
    case "SSHFP":
      return english
        ? "algorithm and type are numbers; fingerprint contains the fingerprint."
        : "algorithm（算法编号）、type（指纹类型）填数值；fingerprint 填指纹"
    case "URI":
      return english
        ? "target is the destination URI; weight is a number. Set priority in the separate Priority field."
        : "target 填目标 URI；weight 填数值权重；优先级在下方单独填写"
    default: return ""
    }
  }

  static func data(type: String, text: String) throws -> JSON {
    let parsed: JSON
    do { parsed = try JSON(data: Data(text.utf8)) } catch {
      throw DNSError(
        message:
          "请填写有效的 JSON 对象，字段名和文本需用双引号 / Enter a valid JSON object with double-quoted field names and text"
      )
    }
    guard case .object(let fields) = parsed, !fields.isEmpty else {
      throw DNSError(message: "记录数据应为非空 JSON 对象 / Record data must be a nonempty JSON object")
    }
    let schema = (try? JSON(data: Data(dataTemplate(type: type).utf8)))?.fields ?? [:]
    for (key, value) in fields {
      if case .number = schema[key] ?? .null {
        guard case .number(let number) = value else {
          throw DNSError(message: "\(key) 应填写数值，不要加引号 / \(key) must be a number without quotes")
        }
        let maximum: Decimal
        switch key {
        case "lat_degrees": maximum = 90
        case "long_degrees": maximum = 180
        case "lat_minutes", "long_minutes": maximum = 59
        case "lat_seconds", "long_seconds": maximum = Decimal(string: "59.999")!
        case "altitude": maximum = Decimal(string: "42849672.95")!
        case "precision_horz", "precision_vert", "size": maximum = 90_000_000
        case "flags": maximum = type == "DNSKEY" ? 65535 : 255
        case "algorithm", "protocol", "digest_type", "matching_type", "selector", "usage":
          maximum = 255
        case "type": maximum = type == "CERT" ? 65535 : 255
        default: maximum = 65535
        }
        let minimum: Decimal = key == "altitude" ? -100000 : 0
        guard number >= minimum, number <= maximum else {
          throw DNSError(
            message: "\(key) 应为 \(minimum)–\(maximum) / \(key) must be \(minimum)–\(maximum)")
        }
        if type != "LOC" {
          var rounded = Decimal()
          var input = number
          NSDecimalRound(&rounded, &input, 0, .plain)
          guard rounded == number else {
            throw DNSError(message: "\(key) 应为整数 / \(key) must be an integer")
          }
        }
      } else if case .string = schema[key] ?? .null {
        guard case .string(let string) = value else {
          throw DNSError(message: "\(key) 应为双引号包围的文本 / \(key) must be double-quoted text")
        }
        if ["certificate", "public_key", "digest", "fingerprint"].contains(key)
          || (key == "target" && ["SRV", "URI"].contains(type))
        {
          guard !string.trimmed.isEmpty else {
            throw DNSError(message: "请填写 \(key) / Enter \(key)")
          }
        }
        if key == "lat_direction" || key == "long_direction" {
          guard (key == "lat_direction" ? ["N", "S"] : ["E", "W"]).contains(string) else {
            throw DNSError(message: "\(key) 方向无效 / Invalid direction for \(key)")
          }
        }
      } else {
        guard case .string = value else {
          if case .number = value { continue }
          throw DNSError(message: "\(key) 只接受文本或数值 / \(key) accepts text or a number")
        }
      }
    }
    return parsed
  }
}
