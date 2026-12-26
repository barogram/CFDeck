import Foundation

struct OriginRevocation {
  let original: JSON
  let zone: Zone

  private func check(_ certificate: JSON) throws {
    guard !original["id"].string.isEmpty,
      certificate["id"] == original["id"],
      certificate["revoked_at"] == .null || certificate["revoked_at"].string.isEmpty,
      !certificate["hostnames"].items.isEmpty,
      certificate["hostnames"].items == original["hostnames"].items
    else { throw DeckError.conflict }
    for name in certificate["hostnames"].items {
      _ = try OriginCertificateDraft.hostname(name.string, zone: zone.name)
    }
    for field in ["certificate", "expires_on", "request_type"] where original[field] != .null {
      guard certificate[field] == original[field] else { throw DeckError.conflict }
    }
  }

  func revoke(api: API, confirmation: String) async throws {
    guard api.allowWrites else { throw DeckError.denied }
    guard confirmation.trimmed.lowercased() == zone.name.lowercased() else {
      throw DeckError("请输入当前域名以确认吊销", "Type this domain to confirm revocation.")
    }
    let site = try await api.json("GET", "/zones/" + zone.id.segment)
    guard site["id"].string == zone.id, site["name"].string == zone.name,
      site["account"]["id"].string == api.accountID
    else { throw DeckError.conflict }
    let path = "/certificates/" + original["id"].string.segment
    try check(try await api.json("GET", path))
    let revoked = try await api.json("DELETE", path)
    guard revoked["id"] == original["id"], !revoked["revoked_at"].string.isEmpty else {
      throw DeckError(
        "吊销请求已提交，请刷新核对证书状态", "Revocation submitted. Refresh to check the certificate status.")
    }
  }
}
