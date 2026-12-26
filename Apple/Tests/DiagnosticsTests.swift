import XCTest

@testable import CFDeckCore

final class DiagnosticsTests: XCTestCase {
  func testResolverNeverSendsAPICredentials() throws {
    let request = try PublicDNS.request(name: "Blog.example.org", type: "A")
    XCTAssertEqual(
      request.url?.absoluteString,
      "https://cloudflare-dns.com/dns-query?name=blog.example.org&type=A")
    XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/dns-json")
    for name in [
      "*.example.org", "localhost", "test.example.org/other", "test.example.org?type=TXT",
    ] {
      XCTAssertThrowsError(try PublicDNS.request(name: name, type: "A"))
    }
    for status in [0, 2, 3] {
      let payload: JSON = [
        "Status": .number(Decimal(status)),
        "Answer": [
          [
            "type": .number(5), "name": "blog.example.org", "TTL": .number(120),
            "data": "edge.example.org",
          ]
        ],
      ]
      let response = try JSONDecoder().decode(PublicDNS.self, from: JSONEncoder().encode(payload))
      XCTAssertEqual(response.hasAnswer(for: "CNAME"), status == 0)
      XCTAssertFalse(response.hasAnswer(for: "A"))
    }
  }

  func testExpiryIgnoresInvalidTimestamps() throws {
    let now = ISO8601DateFormatter().date(from: "2026-03-11T10:00:00Z")!
    let item: JSON = [
      "domain_name": "example.org", "registry_expires_at": "2026-03-18T10:00:00.123Z",
    ]
    let expiry = try XCTUnwrap(DomainRenewal(item, now: now))
    XCTAssertEqual(expiry.days, 7)
    XCTAssertEqual(expiry.id, "example.org")
    XCTAssertNil(DomainRenewal(["expires_on": "unknown"], now: now))
  }

  func testWorkerTotalsAreIndependentOfRankings() async throws {
    var api = API(accountID: "acct", secret: "fixture", allowWrites: false)
    api.testReply = { request in
      let query = try JSON(data: XCTUnwrap(request.httpBody))
      XCTAssertTrue(query["query"].string.contains("sum_errors_DESC"))
      let usage: JSON = [
        "totals": [["sum": ["requests": .number(7100), "errors": .number(18)]]],
        "failures": [
          ["sum": ["errors": .number(8), "requests": .number(120)], "dimensions": ["scriptName": "media"]],
          ["sum": ["errors": .number(0), "requests": .number(20)], "dimensions": ["scriptName": "blog"]],
        ],
      ]
      let result: JSON = ["data": ["viewer": ["accounts": [usage]]]]
      return (try JSONEncoder().encode(result), 200)
    }
    let result = try await WorkerActivity.read(api: api, at: Date(), includeScripts: true)
    XCTAssertEqual(result?.byScript["media"]?.requests, 120)
    XCTAssertEqual(result?.byScript["blog"]?.errors, 0)
    XCTAssertNil(result?.byScript["unknown"])
    XCTAssertEqual(result?.errors, 18)
    XCTAssertEqual(result?.requests, 7100)
    XCTAssertEqual(result?.failures.map(\.name), ["media"])
  }
}
