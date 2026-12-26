import XCTest

@testable import CFDeckCore

final class NetworkMutationTests: XCTestCase {
  private let zone = Zone(id: "site", name: "example.org", status: "active")
  private let certificate: JSON = [
    "id": "test-refactor-cert", "hostnames": ["example.org", "*.example.org"],
    "expires_on": "2027-01-01T00:00:00Z", "request_type": "origin-ecc",
  ]

  func testTunnelListMetadataDoesNotBlockRouteUpdate() {
    let current: JSON = [
      "id": "route", "network": "10.10.0.0/24", "tunnel_id": "tunnel", "comment": "Office",
      "virtual_network_id": "network", "deleted_at": .null,
    ]
    var listed = current
    listed["tunnel_name"] = "Home"
    listed["virtual_network_name"] = "Default"
    listed["tun_type"] = "cfd_tunnel"
    XCTAssertTrue(TunnelRevision.matches(current, listed, network: false))
    for key in ["id", "network", "tunnel_id", "comment", "virtual_network_id", "deleted_at"] {
      var changed = current
      changed[key] = "changed"
      XCTAssertFalse(TunnelRevision.matches(changed, listed, network: false), key)
    }
    XCTAssertFalse(TunnelRevision.matches([:], [:], network: false))
  }

  func testOriginRevocationChecksIdentityAndUsesCertificateEndpoint() async throws {
    let fixture = RevocationFixture(certificate: certificate)
    var api = API(accountID: "account", secret: "isolated-token", allowWrites: true)
    api.testReply = { try await fixture.reply($0) }
    try await OriginRevocation(original: certificate, zone: zone).revoke(
      api: api, confirmation: "example.org")
    let calls = await fixture.calls
    XCTAssertEqual(
      calls,
      [
        "GET /client/v4/zones/site", "GET /client/v4/certificates/test-refactor-cert",
        "DELETE /client/v4/certificates/test-refactor-cert",
      ])
  }

  func testOriginRevocationRefusesDifferentResourcesAndReadonly() async throws {
    for mode in ["account", "id", "changed", "outside", "revoked", "readonly", "confirmation"] {
      let fixture = RevocationFixture(certificate: certificate, mode: mode)
      var api = API(accountID: "account", secret: "isolated-token", allowWrites: mode != "readonly")
      api.testReply = { try await fixture.reply($0) }
      do {
        try await OriginRevocation(original: certificate, zone: zone).revoke(
          api: api, confirmation: mode == "confirmation" ? "wrong.org" : "example.org")
        XCTFail(mode)
      } catch {
        let calls = await fixture.calls
        XCTAssertFalse(calls.contains { $0.hasPrefix("DELETE ") }, mode)
      }
    }
  }
}

private actor RevocationFixture {
  let certificate: JSON
  let mode: String
  private(set) var calls: [String] = []
  init(certificate: JSON, mode: String = "") {
    self.certificate = certificate
    self.mode = mode
  }
  func reply(_ request: URLRequest) throws -> (Data, Int) {
    let call = (request.httpMethod ?? "") + " " + (request.url?.path ?? "")
    calls.append(call)
    var result: JSON
    if call == "GET /client/v4/zones/site" {
      result = [
        "id": "site", "name": "example.org",
        "account": ["id": .string(mode == "account" ? "other" : "account")],
      ]
    } else if call == "GET /client/v4/certificates/test-refactor-cert" {
      result = certificate
      if mode == "id" { result["id"] = "other" }
      if mode == "changed" { result["expires_on"] = "2028-01-01" }
      if mode == "outside" { result["hostnames"] = ["example.net"] }
      if mode == "revoked" { result["revoked_at"] = "2026-01-01" }
    } else {
      XCTAssertEqual(call, "DELETE /client/v4/certificates/test-refactor-cert")
      result = ["id": certificate["id"], "revoked_at": "2026-12-25T00:00:00Z"]
    }
    return (try JSONEncoder().encode(["success": .bool(true), "result": result] as JSON), 200)
  }
}
