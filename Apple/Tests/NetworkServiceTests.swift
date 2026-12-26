import XCTest

@testable import CFDeckCore

private let routeFixture: JSON = [
  "id": "test-refactor-route", "hostname": "nas.internal.example.org", "match_type": "suffix",
  "tunnel_id": "f70ff985-a4ef-4643-bbbc-4a0ed4fc8415", "comment": "Office", "deleted_at": .null,
]
private let accessTokenFixture: JSON = [
  "id": "test-refactor-token", "name": "CI deploy", "client_id": "client-id", "duration": "8760h",
  "enabled": .bool(true), "tags": ["environment": "production"],
  "client_secret_version": .number(3),
]

final class NetworkServiceTests: XCTestCase {
  func testHostnamePayloadAndDefaults() throws {
    var draft = PrivateHostnameRoute(original: nil)
    draft.hostname = " NAS.INTERNAL.EXAMPLE.ORG. "
    draft.tunnelID = routeFixture["tunnel_id"].string
    XCTAssertEqual(try draft.body()["hostname"], routeFixture["hostname"])
    for bad in [
      "", "*.example.org", "https://example.org", "example..org", "-nas.local", "nás.local",
    ] {
      draft.hostname = bad
      XCTAssertThrowsError(try draft.body(), bad)
    }
    var original = routeFixture
    original["match_type"] = .null
    XCTAssertTrue(PrivateHostnameRoute.matches(routeFixture, original))
    var altered = routeFixture
    altered["match_type"] = "exact"
    XCTAssertFalse(PrivateHostnameRoute.matches(altered, original))
  }
  func testHostnameCreateEditAndConflict() async throws {
    for mode in ["create", "edit", "conflict", "readonly", "tunnel"] {
      let fixture = NetworkFixture(mode: mode)
      let original: JSON? = mode == "create" ? nil : routeFixture
      var draft = PrivateHostnameRoute(original: original)
      draft.hostname = "backup.internal.example.org"
      draft.tunnelID = routeFixture["tunnel_id"].string
      var api = API(accountID: "acct", secret: "isolated-fixture", allowWrites: mode != "readonly")
      api.testReply = { try await fixture.reply($0) }
      do {
        let (result, verified) = try await draft.save(api: api)
        XCTAssertTrue(["create", "edit"].contains(mode))
        XCTAssertTrue(verified)
        XCTAssertEqual(result["hostname"], "backup.internal.example.org")
      } catch { XCTAssertFalse(["create", "edit"].contains(mode)) }
      let calls = await fixture.calls
      let writes = calls.filter { $0.hasPrefix("POST ") || $0.hasPrefix("PATCH ") }
      XCTAssertEqual(writes.count, ["create", "edit"].contains(mode) ? 1 : 0)
    }
  }
  func testHostnameDeleteChecksCurrentRevision() async throws {
    for mode in ["edit", "conflict"] {
      let fixture = NetworkFixture(mode: mode)
      var api = API(accountID: "acct", secret: "isolated-fixture", allowWrites: true)
      api.testReply = { try await fixture.reply($0) }
      do {
        try await PrivateHostnameRoute.remove(api: api, original: routeFixture)
        XCTAssertEqual(mode, "edit")
      } catch { XCTAssertEqual(mode, "conflict") }
      let calls = await fixture.calls
      XCTAssertEqual(calls.filter { $0.hasPrefix("DELETE ") }.count, mode == "edit" ? 1 : 0)
    }
  }
  func testServiceTokenDraftPreservesVersionAndTags() throws {
    var draft = AccessServiceTokenDraft(original: accessTokenFixture)
    draft.name = "Build pipeline"
    let body = try draft.body()
    XCTAssertEqual(body["client_secret_version"], .number(3))
    XCTAssertEqual(body["tags"], accessTokenFixture["tags"])
    XCTAssertNil(body.fields["client_secret"])
    for duration in ["24h", "8760h", "2h45m", "300ms", "forever"] {
      draft.duration = duration
      XCTAssertNoThrow(try draft.body())
    }
    for duration in ["", "one year", "-1h", "24days"] {
      draft.duration = duration
      XCTAssertThrowsError(try draft.body())
    }
    draft.duration = "24h"
    draft.tags = #"{"environment":42}"#
    XCTAssertThrowsError(try draft.body())
  }
  func testServiceTokenCreateRetainsOneTimeSecretAndUpdateDoesNotRotate() async throws {
    for creating in [true, false] {
      let fixture = NetworkFixture(mode: creating ? "token-create" : "token-edit")
      var api = API(accountID: "acct", secret: "isolated-fixture", allowWrites: true)
      api.testReply = { try await fixture.reply($0) }
      var draft = AccessServiceTokenDraft(original: creating ? nil : accessTokenFixture)
      draft.name = "Build pipeline"
      let (result, confirmed) = try await draft.save(api: api)
      XCTAssertTrue(confirmed)
      XCTAssertEqual(result["client_secret"].string, creating ? "one-time-fixture" : "")
      let body = await fixture.lastBody
      if !creating { XCTAssertEqual(body["client_secret_version"], .number(3)) }
    }
  }
  func testServiceTokenActionsRejectConflictAndPreserveSecretOnRotation() async throws {
    for action in ["rotate", "refresh", "delete"] {
      for conflict in [false, true] {
        let fixture = NetworkFixture(mode: conflict ? "token-conflict" : "token-edit")
        var api = API(accountID: "acct", secret: "isolated-fixture", allowWrites: true)
        api.testReply = { try await fixture.reply($0) }
        do {
          let result = try await AccessServiceTokenService(api: api).perform(
            action, original: accessTokenFixture)
          XCTAssertFalse(conflict)
          if action == "rotate" { XCTAssertEqual(result["client_secret"], "one-time-fixture") }
        } catch { XCTAssertTrue(conflict) }
        let calls = await fixture.calls
        XCTAssertEqual(calls.filter { !$0.hasPrefix("GET ") }.count, conflict ? 0 : 1)
      }
    }
  }
}

private actor NetworkFixture {
  let mode: String
  var route = routeFixture
  var token = accessTokenFixture
  private(set) var calls: [String] = []
  private(set) var lastBody: JSON = .null
  init(mode: String) { self.mode = mode }
  func reply(_ request: URLRequest) throws -> (Data, Int) {
    let path = request.url?.path ?? ""
    let method = request.httpMethod ?? ""
    calls.append(method + " " + path)
    let value: JSON
    if path.contains("/cfd_tunnel/") {
      value = ["id": .string(mode == "tunnel" ? "other" : route["tunnel_id"].string)]
    } else if path.contains("/routes/hostname") {
      if method == "GET" {
        var current = route
        if mode == "conflict" { current["comment"] = "changed-elsewhere" }
        value = current
      } else if method == "DELETE" {
        value = route
      } else {
        let body = try JSON(data: XCTUnwrap(request.httpBody))
        lastBody = body
        for (key, value) in body.fields { route[key] = value }
        value = route
      }
    } else {
      if method == "GET" {
        var current = token
        if mode == "token-conflict" { current["name"] = "changed-elsewhere" }
        value = current
      } else if method == "PUT" || mode == "token-create" {
        let body = try JSON(data: XCTUnwrap(request.httpBody))
        lastBody = body
        for (key, value) in body.fields { token[key] = value }
        var result = token
        if mode == "token-create" { result["client_secret"] = "one-time-fixture" }
        value = result
      } else if path.hasSuffix("/rotate") {
        var result = token
        result["client_secret"] = "one-time-fixture"
        value = result
      } else {
        value = token
      }
    }
    return (try JSONEncoder().encode(["success": .bool(true), "result": value] as JSON), 200)
  }
}
