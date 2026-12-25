import XCTest

@testable import CFDeckCore

private let mailZone = Zone(id: "zone-a", name: "example.org", status: "active")
private let originalMailRule: JSON = [
  "id": "test-refactor-mail", "name": "", "enabled": .bool(true), "priority": .number(47),
  "source": "api", "matchers": [["type": "literal", "field": "to", "value": "mail@example.org"]],
  "actions": [["type": "forward", "value": ["inbox@example.net"]]],
  "created": "2026-01-01", "is_default": .bool(false),
]

final class MailRuleTests: XCTestCase {
  func testNormalRuleWithServerMetadataKeepsWritableConfiguration() throws {
    var draft = MailRuleDraft(original: originalMailRule, catchAll: false)
    draft.alias = "renamed@example.org"
    draft.enabled = false
    let body = try draft.payload(zone: mailZone)
    XCTAssertEqual(body["name"], "")
    XCTAssertEqual(body["priority"], .number(47))
    XCTAssertEqual(body["source"], "api")
    XCTAssertEqual(body["actions"], originalMailRule["actions"])
    XCTAssertEqual(body["matchers"].items.first?["value"], "renamed@example.org")
    XCTAssertEqual(body["enabled"], .bool(false))
    for key in ["id", "tag", "created", "is_default"] { XCTAssertNil(body.fields[key]) }
  }

  func testWranglerOwnershipAndActionChanges() throws {
    var owned = originalMailRule
    owned["source"] = "wrangler"
    owned["owner_worker_tag"] = "worker-owner"
    var draft = MailRuleDraft(original: owned, catchAll: false)
    draft.action = "worker"
    draft.worker = "mail-handler"
    let worker = try draft.payload(zone: mailZone)
    XCTAssertEqual(worker["actions"], [["type": "worker", "value": ["mail-handler"]]])
    XCTAssertEqual(worker["owner_worker_tag"], "worker-owner")
    XCTAssertEqual(worker["source"], "wrangler")
    draft.action = "drop"
    let drop = try draft.payload(zone: mailZone)
    XCTAssertEqual(drop["actions"].items.first?["type"], "drop")
    XCTAssertTrue(drop["actions"].items.first?["value"].items.isEmpty ?? true)
  }

  func testUnsupportedBehaviorIsPreservedByRejectingDestructiveSimplification() {
    var multiple = originalMailRule
    multiple["actions"] = [
      ["type": "forward", "value": ["inbox@example.net", "second@example.net"]]
    ]
    XCTAssertThrowsError(
      try MailRuleDraft(original: multiple, catchAll: false).payload(zone: mailZone))
    var outside = MailRuleDraft(original: originalMailRule, catchAll: false)
    outside.alias = "mail@example.net"
    XCTAssertThrowsError(try outside.payload(zone: mailZone))
  }

  func testSaveUpdatesExistingRuleAndReadsBack() async throws {
    let fixture = MailFixture(original: originalMailRule)
    var draft = MailRuleDraft(original: originalMailRule, catchAll: false)
    draft.alias = "renamed@example.org"
    draft.enabled = false
    let verified = try await draft.save(api: client(fixture), zone: mailZone)
    XCTAssertTrue(verified)
    let calls = await fixture.calls
    XCTAssertEqual(
      calls.filter { $0.hasPrefix("PUT ") },
      ["PUT /client/v4/zones/zone-a/email/routing/rules/test-refactor-mail"])
    XCTAssertEqual(calls.last, "GET /client/v4/zones/zone-a/email/routing/rules/test-refactor-mail")
    XCTAssertFalse(calls.contains { $0.hasPrefix("POST ") })
    let saved = await fixture.stored
    XCTAssertEqual(saved["name"], "")
    XCTAssertEqual(saved["priority"], .number(47))
    XCTAssertEqual(saved["source"], "api")
    XCTAssertEqual(saved["actions"], originalMailRule["actions"])
  }

  func testChangeDestinationAndCreateRule() async throws {
    for original in [originalMailRule, nil] {
      let fixture = MailFixture(original: original ?? originalMailRule)
      var draft = MailRuleDraft(original: original, catchAll: false)
      draft.name = "Orders"
      draft.alias = "orders@example.org"
      draft.destination = "orders@example.net"
      let confirmed = try await draft.save(api: client(fixture), zone: mailZone)
      XCTAssertTrue(confirmed)
      let calls = await fixture.calls
      let saved = await fixture.stored
      XCTAssertEqual(saved["actions"], [["type": "forward", "value": ["orders@example.net"]]])
      XCTAssertEqual(saved["name"], "Orders")
      XCTAssertEqual(calls.filter { $0.hasPrefix("POST ") }.count, original == nil ? 1 : 0)
      XCTAssertEqual(calls.filter { $0.hasPrefix("PUT ") }.count, original == nil ? 0 : 1)
    }
  }

  func testLegacyTagAndCatchAllUsePut() async throws {
    var legacy = originalMailRule
    legacy["id"] = .null
    legacy["tag"] = "test-refactor-legacy"
    let legacyStore = MailFixture(original: legacy)
    let legacyOK = try await MailRuleDraft(original: legacy, catchAll: false).save(
      api: client(legacyStore), zone: mailZone)
    XCTAssertTrue(legacyOK)
    let legacyCalls = await legacyStore.calls
    XCTAssertTrue(
      legacyCalls.contains("PUT /client/v4/zones/zone-a/email/routing/rules/test-refactor-legacy"))
    var all = originalMailRule
    all["matchers"] = [["type": "all", "field": .null, "value": .null]]
    let allStore = MailFixture(original: all, catchAll: true)
    let allOK = try await MailRuleDraft(original: all, catchAll: true).save(
      api: client(allStore), zone: mailZone)
    XCTAssertTrue(allOK)
    let allCalls = await allStore.calls
    XCTAssertTrue(allCalls.contains("PUT /client/v4/zones/zone-a/email/routing/rules/catch_all"))
    let allSaved = await allStore.stored
    XCTAssertNil(allSaved.fields["priority"])
    XCTAssertEqual(allSaved["matchers"].items.first?["type"], "all")
  }

  func testConflictsUnverifiedAddressAndReadonlyNeverWrite() async throws {
    for mode in ["conflict", "unverified", "account", "name", "id", "readonly", "missingID"] {
      var rule = originalMailRule
      if mode == "missingID" { rule["id"] = .null }
      let fixture = MailFixture(original: rule, mode: mode)
      do {
        _ = try await MailRuleDraft(original: rule, catchAll: false).save(
          api: client(fixture, writes: mode != "readonly"), zone: mailZone)
        XCTFail("Accepted invalid state: " + mode)
      } catch {
        let calls = await fixture.calls
        XCTAssertFalse(calls.contains { $0.hasPrefix("POST ") || $0.hasPrefix("PUT ") }, mode)
      }
    }
  }

  func testUnconfirmedReadbackDoesNotResubmit() async throws {
    let fixture = MailFixture(original: originalMailRule, mode: "readback")
    var draft = MailRuleDraft(original: originalMailRule, catchAll: false)
    draft.enabled = false
    let verified = try await draft.save(api: client(fixture), zone: mailZone)
    XCTAssertFalse(verified)
    let calls = await fixture.calls
    XCTAssertEqual(calls.filter { $0.hasPrefix("PUT ") }.count, 1)
  }

  private func client(_ fixture: MailFixture, writes: Bool = true) -> API {
    var api = API(accountID: "account-a", secret: "isolated-fixture", allowWrites: writes)
    api.testReply = { try await fixture.reply($0) }
    return api
  }
}

private actor MailFixture {
  private let original: JSON
  private let catchAll: Bool
  private let mode: String
  private(set) var stored: JSON
  private(set) var calls: [String] = []
  private var wrote = false

  init(original: JSON, catchAll: Bool = false, mode: String = "") {
    self.original = original
    self.stored = original
    self.catchAll = catchAll
    self.mode = mode
  }

  func reply(_ request: URLRequest) throws -> (Data, Int) {
    guard let url = request.url, url.host == "api.cloudflare.com" else { throw DeckError.denied }
    let method = request.httpMethod ?? ""
    let path = url.path
    calls.append(method + " " + path)
    let result: JSON
    if method == "GET" && path == "/client/v4/zones/zone-a" {
      result = [
        "id": .string(mode == "id" ? "foreign" : "zone-a"),
        "name": .string(mode == "name" ? "foreign.org" : "example.org"),
        "account": ["id": .string(mode == "account" ? "foreign" : "account-a")],
      ]
    } else if method == "GET" && path == "/client/v4/accounts/account-a/email/routing/addresses" {
      result = [
        [
          "id": "dest", "email": "inbox@example.net",
          "verified": .string(mode == "unverified" ? "" : "2026-01-01T00:00:00Z"),
        ],
        ["id": "orders", "email": "orders@example.net", "verified": "2026-01-01T00:00:00Z"],
      ]
    } else if method == "POST" && path == "/client/v4/zones/zone-a/email/routing/rules" {
      stored = try JSON(data: XCTUnwrap(request.httpBody))
      stored["id"] = original["id"]
      stored["priority"] = .number(0)
      stored["source"] = "api"
      wrote = true
      result = stored
    } else {
      let identifier = catchAll ? "catch_all" : original.first("id", "tag")
      guard !identifier.isEmpty, path == "/client/v4/zones/zone-a/email/routing/rules/" + identifier
      else {
        throw DeckError.unexpected
      }
      if method == "GET" {
        var latest = stored
        latest["modified"] = .string(wrote ? "after" : "before")
        if mode == "conflict" || (mode == "readback" && wrote) {
          latest["name"] = "changed-elsewhere"
        }
        result = latest
      } else if method == "PUT" {
        stored = try JSON(data: XCTUnwrap(request.httpBody))
        stored["id"] = .string(original.first("id", "tag"))
        wrote = true
        result = stored
      } else {
        throw DeckError.denied
      }
    }
    let body: JSON = [
      "success": .bool(true), "result": result,
      "result_info": ["total_pages": .number(1)],
    ]
    return (try JSONEncoder().encode(body), 200)
  }
}
