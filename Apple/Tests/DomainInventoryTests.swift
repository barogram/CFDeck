import XCTest

@testable import CFDeckCore

final class DomainInventoryTests: XCTestCase {
  let site: JSON = [
    "id": "edge", "name": "Example.org.", "status": "active", "original_registrar": "Legacy",
  ]
  let registration: JSON = ["domain_name": "example.org", "expires_at": "2030-07-02T12:00:00Z"]
  let client = API(accountID: "account-a", secret: "fixture-token", allowWrites: false)

  func testMergesRegistrationsWithoutGuessingParentDomains() {
    let directory = DomainEntry.merge(
      sites: [site, ["id": "sub", "name": "api.example.org"]],
      registrations: [registration, ["domain_name": "example.net"]])
    XCTAssertEqual(directory.map(\.name), ["api.example.org", "example.net", "example.org"])
    XCTAssertNil(directory[0].registration)
    XCTAssertNil(directory[1].site)
    XCTAssertEqual(directory[2].registration, registration)
    XCTAssertEqual(directory[2].site, site)
  }

  func testCountsDNSFromMetadataOnly() async throws {
    var api = client
    api.testReply = { request in
      XCTAssertEqual(request.httpMethod, "GET")
      XCTAssertEqual(request.url?.query, "page=1&per_page=1")
      return (Data(#"{"result":[{}],"result_info":{"total_count":197}}"#.utf8), 200)
    }
    let count = try await api.dnsCount(zoneID: "edge")
    XCTAssertEqual(count, 197)
    api.testReply = { _ in (Data(#"{"result":[{}]}"#.utf8), 200) }
    do {
      _ = try await api.dnsCount(zoneID: "edge")
      XCTFail("A single row is not a total")
    } catch { XCTAssertTrue(error is DeckError) }
  }

  func testMailRulesAcrossPagesAndDuplicateGuard() async throws {
    var api = client
    api.testReply = { request in
      let page2 = request.url?.query?.hasPrefix("page=2&") == true
      let body =
        page2
        ? #"{"result":[{"tag":"b","enabled":false}],"result_info":{"total_count":2,"total_pages":2}}"#
        : #"{"result":[{"id":"a","enabled":true}],"result_info":{"total_count":2,"total_pages":2}}"#
      return (Data(body.utf8), 200)
    }
    let count = try await api.mailRuleCount(path: "/zones/edge/email/routing/rules")
    XCTAssertEqual(count, RuleCount(enabled: 1, total: 2))
    api.testReply = { _ in
      (
        Data(
          #"{"result":[{"id":"a","enabled":true}],"result_info":{"total_count":2,"total_pages":2}}"#
            .utf8), 200
      )
    }
    do {
      _ = try await api.mailRuleCount(path: "/zones/edge/email/routing/rules")
      XCTFail("Duplicate page")
    } catch { XCTAssertTrue(error is DeckError) }
  }

  func testSiteStateCannotStandInForRouting() {
    XCTAssertEqual(RoutingState(site), .unknown)
    XCTAssertEqual(
      RoutingState(["status": "misconfigured/locked", "enabled": .bool(true)]), .misconfigured)
    XCTAssertEqual(RoutingState(["status": "ready", "enabled": .bool(true)]), .enabled)
    XCTAssertEqual(RoutingState(["enabled": .bool(false)]), .disabled)
    XCTAssertEqual(RoutingState(["status": "unconfigured"]), .unconfigured)
  }

  func testRegistrationSummaryKeepsTransferStateWithoutContactInfo() async throws {
    var api = client
    api.testReply = { _ in
      let data =
        #"{"result":[{"domain_name":"example.net","status":"transfer_pending","contacts":{"email":"team@example.net"}}]}"#
      return (Data(data.utf8), 200)
    }
    let rows = try await api.overviewRows(.registrar)
    XCTAssertEqual(rows, [["domain_name": "example.net", "status": "transfer_pending"]])
  }

  func testUnknownRegistrarNeverUsesHistoricValue() async throws {
    let entry = DomainEntry(name: "example.org", site: site, registration: nil)
    let reading = await DomainReading.read(entry, account: Account(), mail: false, now: Date())
    XCTAssertNil(reading.registrar)
    XCTAssertNil(reading.renewal)
    XCTAssertNil(reading.records)
    let linked = DomainEntry(name: "example.org", site: site, registration: registration)
    let registered = await DomainReading.read(linked, account: Account(), mail: false, now: Date())
    XCTAssertEqual(registered.registrar, "Cloudflare")
    XCTAssertEqual(registered.renewal?.id, "example.org")
  }
}
