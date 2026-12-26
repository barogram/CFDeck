import Foundation

struct DomainDiscovery: Sendable {
  let api: API

  struct Price: Equatable, Sendable {
    let currency: String
    let registration: Decimal
    let renewal: Decimal

    func formatted(_ amount: Decimal, locale: Locale) -> String {
      amount.formatted(.currency(code: currency).locale(locale))
    }
  }

  struct Result: Identifiable, Equatable, Sendable {
    let name: String
    let registrable: Bool
    let tier: String
    let reason: String
    let price: Price?
    var id: String { name }

    func explanation(english: Bool) -> String? {
      let labels: [String: (String, String)] = [
        "domain_unavailable": ("已注册、保留或暂不可注册", "Registered, reserved or unavailable"),
        "domain_premium": ("溢价域名，API 暂不支持注册", "Premium domain. API registration is unavailable"),
        "extension_not_supported_via_api": (
          "此后缀暂不支持 API 注册，可前往 Cloudflare 查询", "This extension requires the Cloudflare dashboard"
        ),
        "extension_not_supported": (
          "Cloudflare Registrar 不支持此后缀", "Extension unsupported by Cloudflare Registrar"
        ),
        "extension_disallows_registration": (
          "注册局已暂停此后缀的新注册", "The registry has suspended new registrations"
        ),
      ]
      guard !reason.isEmpty else {
        return tier == "premium"
          ? (english ? "Premium domain. Check the dashboard" : "溢价域名，请在 Cloudflare 核实") : nil
      }
      guard let value = labels[reason] else {
        return (english ? "Registration restriction · " : "注册受限 · ") + reason
      }
      return english ? value.1 : value.0
    }
  }

  var dashboard: URL? {
    guard !api.accountID.isEmpty,
      api.accountID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    else { return nil }
    return URL(string: "https://dash.cloudflare.com/" + api.accountID + "/domains/registrations")
  }

  static func domain(_ input: String) throws -> String {
    var name = input.trimmed.lowercased()
    if name.hasSuffix(".") { name.removeLast() }
    let labels = name.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...253).contains(name.utf8.count), labels.count >= 2,
      labels.allSatisfy({ label in
        (1...63).contains(label.utf8.count)
          && label.range(of: "^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$", options: .regularExpression)
            != nil
      }), let last = labels.last, last.contains(where: { $0.isLetter })
    else {
      throw DeckError(
        "请输入完整域名，如 example.com。国际化域名请使用 Punycode",
        "Enter a full domain such as example.com. Use Punycode for internationalized names.")
    }
    return name
  }

  func search(_ input: String) async throws -> [Result] {
    let query = input.trimmed
    guard (1...100).contains(query.count),
      !query.contains(where: {
        $0.isNewline || $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
      })
    else {
      throw DeckError("请输入 1–100 个字符的关键词或域名", "Enter a keyword or domain of 1–100 characters")
    }
    let result = try await api.json(
      "GET", api.root + "/registrar/domain-search", query: ["q": query, "limit": "20"])
    try Task.checkCancellation()
    return try Self.decode(result)
  }

  func check(_ input: String) async throws -> Result {
    let name = try Self.domain(input)
    let result = try await api.json(
      "POST", api.root + "/registrar/domain-check", body: ["domains": [.string(name)]])
    try Task.checkCancellation()
    let values = try Self.decode(result)
    guard values.count == 1, values[0].name == name else { throw DeckError.unexpected }
    return values[0]
  }

  static func decode(_ result: JSON) throws -> [Result] {
    guard case .array(let domains) = result["domains"] else { throw DeckError.unexpected }
    var names = Set<String>()
    return try domains.map { row in
      guard case .string(let input) = row["name"],
        let name = try? domain(input), names.insert(name).inserted,
        case .bool(let registrable) = row["registrable"]
      else { throw DeckError.unexpected }
      let price: Price?
      if row["pricing"] == .null {
        price = nil
      } else {
        let pricing = row["pricing"]
        let currency = pricing["currency"].string
        guard currency.count == 3, currency.utf8.allSatisfy({ (65...90).contains($0) }),
          let registration = amount(pricing["registration_cost"]),
          let renewal = amount(pricing["renewal_cost"])
        else { throw DeckError.unexpected }
        price = Price(currency: currency, registration: registration, renewal: renewal)
      }
      for key in ["tier", "reason"] where row[key] != .null {
        guard case .string = row[key] else { throw DeckError.unexpected }
      }
      return Result(
        name: name, registrable: registrable, tier: row["tier"].string,
        reason: row["reason"].string, price: price)
    }
  }

  private static func amount(_ value: JSON) -> Decimal? {
    let raw: String
    switch value {
    case .string(let text): raw = text
    case .number(let number): return number >= 0 && !number.isNaN ? number : nil
    default: return nil
    }
    guard raw.range(of: "^[0-9]+(?:\\.[0-9]+)?$", options: .regularExpression) != nil,
      let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")), !amount.isNaN
    else { return nil }
    return amount
  }
}
