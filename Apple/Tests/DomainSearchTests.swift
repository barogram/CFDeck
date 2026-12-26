import XCTest

@testable import CFDeckCore

final class DomainSearchTests: XCTestCase {
  private var api: API {
    API(accountID: "account-a", secret: "fixture-token", allowWrites: false)
  }
  private var available: JSON {
    [
      "name": "river-notes.dev", "registrable": .bool(true), "tier": "standard",
      "pricing": ["currency": "USD", "registration_cost": "10.11", "renewal_cost": "11.23"],
    ]
  }

  func testSearchUsesReadOnlyGetAndPreservesPricePrecision() async throws {
    let row = available
    var client = api
    client.testReply = { request in
      XCTAssertEqual(request.httpMethod, "GET")
      XCTAssertEqual(request.url?.path, "/client/v4/accounts/account-a/registrar/domain-search")
      let query = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?
        .queryItems
      XCTAssertEqual(query?.first { $0.name == "q" }?.value, "river notes")
      XCTAssertEqual(query?.first { $0.name == "limit" }?.value, "20")
      XCTAssertNil(request.httpBody)
      return (
        try JSONEncoder().encode(JSON(dictionaryLiteral: ("result", ["domains": [row]]))), 200
      )
    }
    let rows = try await DomainDiscovery(api: client).search("  river notes  ")
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.first?.price?.registration, Decimal(string: "10.11"))
    XCTAssertEqual(rows.first?.price?.renewal, Decimal(string: "11.23"))
  }

  func testReadOnlyCheckAcceptsOnlyItsOwnExactPostPath() throws {
    let client = api
    XCTAssertNoThrow(try client.build("POST", client.root + "/registrar/domain-check"))
    for path in [
      client.root + "/registrar/domain-check/",
      client.root + "/registrar/domain-check/registrations",
      "/accounts/other/registrar/domain-check", client.root + "/registrar/registrations",
      client.root + "/registrar-sandbox/domain-check",
    ] {
      XCTAssertThrowsError(try client.build("POST", path))
    }
    XCTAssertThrowsError(try client.build("DELETE", client.root + "/registrar/domain-check"))
    var integration = client
    integration.connection = Connection()
    XCTAssertThrowsError(try integration.build("POST", client.root + "/registrar/domain-check"))
  }

  func testCheckNormalizesNameAndRequiresMatchingResult() async throws {
    for unexpected in [false, true] {
      var row = available
      if unexpected { row["name"] = "other.dev" }
      let response = row
      var client = api
      client.testReply = { request in
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/client/v4/accounts/account-a/registrar/domain-check")
        XCTAssertEqual(
          try JSON(data: XCTUnwrap(request.httpBody)), ["domains": ["river-notes.dev"]])
        return (
          try JSONEncoder().encode(JSON(dictionaryLiteral: ("result", ["domains": [response]]))),
          200
        )
      }
      do {
        let result = try await DomainDiscovery(api: client).check("  River-Notes.DEV. ")
        XCTAssertFalse(unexpected)
        XCTAssertTrue(result.registrable)
      } catch { XCTAssertTrue(unexpected) }
    }
  }

  func testInvalidInputIsRejectedBeforeNetwork() async throws {
    var client = api
    client.testReply = { _ in
      XCTFail("Invalid input reached the network")
      throw DeckError.unexpected
    }
    let store = DomainDiscovery(api: client)
    for name in [
      "", "river notes.dev", "https://river.dev", "river.dev/path", "127.0.0.1", "*.river.dev",
      "a..dev", "_mail.dev", "-river.dev", "river-.dev", "river", "例子.com",
    ] {
      do {
        _ = try await store.check(name)
        XCTFail("Accepted invalid domain: " + name)
      } catch {}
    }
    for query in ["", " \n ", String(repeating: "a", count: 101), "river\nnotes"] {
      do {
        _ = try await store.search(query)
        XCTFail("Accepted invalid search")
      } catch {}
    }
    XCTAssertEqual(try DomainDiscovery.domain("xn--fsqu00a.xn--55qx5d"), "xn--fsqu00a.xn--55qx5d")
  }

  func testUnavailableReasonsAndMalformedResults() throws {
    let unavailable: JSON = [
      "name": "river.dev", "registrable": .bool(false), "reason": "domain_unavailable",
    ]
    let row = try XCTUnwrap(DomainDiscovery.decode(["domains": [unavailable]]).first)
    XCTAssertFalse(row.registrable)
    XCTAssertNil(row.price)
    XCTAssertEqual(row.explanation(english: true), "Registered, reserved or unavailable")
    XCTAssertTrue(try DomainDiscovery.decode(["domains": []]).isEmpty)
    for response: JSON in [
      [:], ["domains": .null], ["domains": [["name": "river.dev"]]],
      ["domains": [["name": "river.dev", "registrable": "true"]]],
      ["domains": [unavailable, unavailable]],
      [
        "domains": [
          [
            "name": "river.dev", "registrable": .bool(true),
            "pricing": ["currency": "USD", "registration_cost": "-1", "renewal_cost": "2"],
          ]
        ]
      ],
      [
        "domains": [
          [
            "name": "river.dev", "registrable": .bool(true),
            "pricing": ["currency": "USD", "registration_cost": "1oops", "renewal_cost": "2"],
          ]
        ]
      ],
    ] {
      XCTAssertThrowsError(try DomainDiscovery.decode(response))
    }
  }

  func testDashboardIsAccountScoped() {
    XCTAssertEqual(
      DomainDiscovery(api: api).dashboard?.absoluteString,
      "https://dash.cloudflare.com/account-a/domains/registrations")
    XCTAssertNil(
      DomainDiscovery(api: API(accountID: "a/../b", secret: "fixture-token", allowWrites: false))
        .dashboard)
  }
}
