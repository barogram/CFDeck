import Foundation

struct OriginCertificateDraft: Sendable {
  enum KeyType: String, CaseIterable, Sendable {
    case rsa = "origin-rsa"
    case ecc = "origin-ecc"
    var label: String { self == .rsa ? "RSA" : "ECC" }
  }
  static let validities = [7, 30, 90, 365, 730, 1095, 5475]
  var csr: String
  var hostnames: [String]
  var keyType: KeyType = .rsa
  var validity = 365

  static func hostname(_ value: String, zone: String) throws -> String {
    let name = value.trimmed.lowercased()
    let root = zone.lowercased()
    let wildcard = name.hasPrefix("*.")
    let domain = wildcard ? String(name.dropFirst(2)) : name
    let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
    guard name.utf8.count <= 253, labels.count >= 2,
      labels.allSatisfy({
        $0.range(of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#, options: .regularExpression) != nil
      }),
      domain == root || domain.hasSuffix("." + root)
    else {
      throw DeckError(
        "证书域名必须属于当前域名，可使用 *. 前缀。国际化域名请使用 Punycode",
        "Use hostnames within this domain, optionally prefixed with *. Use Punycode for internationalized names."
      )
    }
    return (wildcard ? "*." : "") + domain
  }

  static func pem(_ value: String, label: String) throws -> String {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
      of: "\r\n", with: "\n")
    let begin = "-----BEGIN " + label + "-----"
    let end = "-----END " + label + "-----"
    guard text.utf8.count <= 32_768, !text.uppercased().contains("PRIVATE KEY"),
      text.hasPrefix(begin + "\n"), text.hasSuffix("\n" + end)
    else { throw invalidCSR }
    let body = String(text.dropFirst(begin.count + 1).dropLast(end.count + 1))
    let encoded = body.replacingOccurrences(of: "\n", with: "")
    guard !body.contains("-----"), !encoded.isEmpty,
      encoded.utf8.allSatisfy({
        (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
          || [43, 47, 61].contains($0)
      }),
      let data = Data(base64Encoded: encoded), data.count >= 16, data.first == 0x30,
      data.base64EncodedString() == encoded
    else { throw invalidCSR }
    // 本地只检查 PEM 边界和编码，签发前由 Cloudflare 验证 CSR。
    return text + "\n"
  }

  static let invalidCSR = DeckError(
    "请粘贴一个有效的 PEM CSR，不要包含私钥或其他 PEM 块",
    "Paste one PEM certificate request. Do not include a private key or other PEM blocks.")

  func body(zone: Zone) throws -> Data {
    let request = try Self.pem(csr, label: "CERTIFICATE REQUEST")
    guard Self.validities.contains(validity), !hostnames.isEmpty else {
      throw DeckError("请选择有效期并填写证书域名", "Select a validity and enter the certificate hostnames.")
    }
    var names: [String] = []
    for value in hostnames {
      let normalized = try Self.hostname(value, zone: zone.name)
      if !names.contains(normalized) { names.append(normalized) }
    }
    return try JSONSerialization.data(
      withJSONObject: [
        "csr": request, "hostnames": names, "request_type": keyType.rawValue,
        "requested_validity": validity,
      ] as [String: Any], options: .sortedKeys)
  }

  func create(api: API, zone: Zone) async throws -> IssuedOriginCertificate {
    guard api.allowWrites else { throw DeckError.denied }
    let payload = try body(zone: zone)
    let latest = try await api.json("GET", "/zones/" + zone.id.segment)
    guard latest["id"].string == zone.id,
      latest["name"].string.lowercased() == zone.name.lowercased(),
      latest["account"]["id"].string == api.accountID
    else { throw DeckError.conflict }
    let result = try await api.json("POST", "/certificates", body: JSON(data: payload))
    guard !result["id"].string.isEmpty,
      let certificate = try? Self.pem(result["certificate"].string, label: "CERTIFICATE")
    else {
      throw DeckError(
        "签发请求已提交，但返回的证书无法读取。请刷新列表核对后再决定是否重试",
        "The issuance request was submitted, but the certificate could not be read. Refresh the list before retrying."
      )
    }
    return IssuedOriginCertificate(
      id: result["id"].string, certificate: certificate,
      expiresOn: result["expires_on"].string)
  }
}

struct IssuedOriginCertificate: Sendable {
  let id, certificate, expiresOn: String
}
