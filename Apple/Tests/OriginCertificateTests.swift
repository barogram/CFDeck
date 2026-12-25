import XCTest

@testable import CFDeckCore

// 隔离数据只验证 PEM 边界，不使用真实证书或私钥。
private let originEnvelope = Data([0x30] + Array(repeating: UInt8(1), count: 31))
  .base64EncodedString()
private var originCSR: String {
  "-----BEGIN CERTIFICATE REQUEST-----\n" + originEnvelope + "\n-----END CERTIFICATE REQUEST-----"
}
private var originPEM: String {
  "-----BEGIN CERTIFICATE-----\n" + originEnvelope + "\n-----END CERTIFICATE-----\n"
}

final class OriginCertificateTests: XCTestCase {
  private let zone = Zone(id: "zone-a", name: "example.org", status: "active")
  func testValidHostnamesAndPayload() throws {
    let draft = OriginCertificateDraft(
      csr: originCSR,
      hostnames: ["EXAMPLE.org", "*.example.org", "blog.example.org", "example.org"], keyType: .ecc,
      validity: 90)
    let value = try JSON(data: draft.body(zone: zone))
    XCTAssertEqual(
      value["hostnames"].items.map(\.string), ["example.org", "*.example.org", "blog.example.org"])
    XCTAssertEqual(value["request_type"].string, "origin-ecc")
    XCTAssertEqual(value["requested_validity"].string, "90")
    XCTAssertEqual(value["csr"].string, originCSR + "\n")
    XCTAssertNil(value.fields["private_key"])
    for name in [
      "example.net", "evilexample.org", "*.com", "foo.*.example.org", "*.*.example.org",
      "example.org.evil.com", "https://example.org", "test..example.org", "-test.example.org",
      "é.example.org",
    ] {
      XCTAssertThrowsError(try OriginCertificateDraft.hostname(name, zone: zone.name), name)
    }
  }
  func testPEMBoundariesAndValidity() throws {
    for csr in [
      "", originCSR + originCSR, "extra\n" + originCSR, originCSR + "\nextra",
      originCSR.replacingOccurrences(of: originEnvelope, with: "invalid!"),
      "-----BEGIN PRIVATE KEY-----\n" + originEnvelope + "\n-----END PRIVATE KEY-----",
      originCSR + "\n-----BEGIN PRIVATE KEY-----\nnot-a-key\n-----END PRIVATE KEY-----",
    ] {
      XCTAssertThrowsError(
        try OriginCertificateDraft(csr: csr, hostnames: [zone.name]).body(zone: zone))
    }
    XCTAssertThrowsError(try OriginCertificateDraft(csr: originCSR, hostnames: []).body(zone: zone))
    XCTAssertThrowsError(
      try OriginCertificateDraft(csr: originCSR, hostnames: [zone.name], validity: 100).body(
        zone: zone))
    for validity in OriginCertificateDraft.validities {
      XCTAssertNoThrow(
        try OriginCertificateDraft(csr: originCSR, hostnames: [zone.name], validity: validity).body(
          zone: zone))
    }
  }
  func testCreateChecksAccountAndZoneBeforeSubmitting() async throws {
    let fixture = OriginFixture()
    var api = API(accountID: "account-a", secret: "fixture-token", allowWrites: true)
    api.testReply = { try await fixture.reply($0) }
    let value = try await OriginCertificateDraft(csr: originCSR, hostnames: [zone.name]).create(
      api: api, zone: zone)
    XCTAssertEqual(value.certificate, originPEM)
    let calls = await fixture.calls
    XCTAssertEqual(calls, ["GET /client/v4/zones/zone-a", "POST /client/v4/certificates"])
  }
  func testRejectsCrossAccountZoneAndReadonlyWithoutPost() async throws {
    for mismatch in ["account", "name", "id"] {
      let fixture = OriginFixture(mismatch: mismatch)
      var api = API(accountID: "account-a", secret: "fixture-token", allowWrites: true)
      api.testReply = { try await fixture.reply($0) }
      do {
        _ = try await OriginCertificateDraft(csr: originCSR, hostnames: [zone.name]).create(
          api: api, zone: zone)
        XCTFail("Mismatched zone must not be accepted")
      } catch { XCTAssertTrue(error is DeckError) }
      let calls = await fixture.calls
      XCTAssertEqual(calls.count, 1)
    }
    let fixture = OriginFixture()
    var api = API(accountID: "account-a", secret: "fixture-token", allowWrites: false)
    api.testReply = { try await fixture.reply($0) }
    do {
      _ = try await OriginCertificateDraft(csr: originCSR, hostnames: [zone.name]).create(
        api: api, zone: zone)
      XCTFail("Read-only request must be rejected")
    } catch { XCTAssertTrue(error is DeckError) }
    let calls = await fixture.calls
    XCTAssertTrue(calls.isEmpty)
  }
}

private actor OriginFixture {
  let mismatch: String
  private(set) var calls: [String] = []
  init(mismatch: String = "") { self.mismatch = mismatch }
  func reply(_ request: URLRequest) throws -> (Data, Int) {
    let key = (request.httpMethod ?? "") + " " + (request.url?.path ?? "")
    calls.append(key)
    let result: JSON
    if request.httpMethod == "GET" {
      result = [
        "id": .string(mismatch == "id" ? "zone-b" : "zone-a"),
        "name": .string(mismatch == "name" ? "example.net" : "example.org"),
        "account": ["id": .string(mismatch == "account" ? "account-b" : "account-a")],
      ]
    } else {
      XCTAssertEqual(key, "POST /client/v4/certificates")
      let body = try JSON(data: XCTUnwrap(request.httpBody))
      XCTAssertEqual(body["hostnames"].items.map(\.string), ["example.org"])
      XCTAssertNil(body.fields["private_key"])
      result = [
        "id": "test-refactor-origin", "certificate": .string(originPEM),
        "expires_on": "2027-12-25T00:00:00Z",
      ]
    }
    return (try JSONEncoder().encode(["success": .bool(true), "result": result] as JSON), 200)
  }
}
