import XCTest

@testable import CFDeckCore

final class TokenServiceTests: XCTestCase {
  let account = String(repeating: "a", count: 32)
  let zone = String(repeating: "b", count: 32)
  let other = String(repeating: "c", count: 32)

  private func group(_ scope: PermissionScope, selectable: Bool = true) -> PermissionGroup {
    PermissionGroup([
      "id": .string(scope.rawValue), "name": "Read", "is_selectable": .bool(selectable),
      "scopes": [.string(scope.rawValue)],
    ])!
  }

  private func rule(_ scope: PermissionScope, _ ids: Set<String>) -> TokenPolicy {
    TokenPolicy(scope: scope, resources: ids, permissions: [scope.rawValue])
  }

  func testSelectedResourcesAndOwnership() throws {
    let zones = rule(.zone, [zone, other])
    let user = rule(.user, [other])
    let accountRule = rule(.account, [account])
    let all = [group(.zone), group(.user), group(.account)]
    for r in [zones, user, accountRule] {
      let value = try r.payload(owner: .user, accountID: account, groups: all)
      let decoded = try TokenPolicy.decode(value, accountID: account)
      XCTAssertEqual(decoded.resources, r.resources)
      XCTAssertEqual(decoded.scope, r.scope)
      XCTAssertEqual(decoded.permissions, r.permissions)
    }
    XCTAssertThrowsError(try user.payload(owner: .account, accountID: account, groups: all))
    XCTAssertThrowsError(
      try zones.payload(owner: .user, accountID: account, groups: [group(.zone, selectable: false)])
    )
    XCTAssertThrowsError(
      try zones.payload(owner: .user, accountID: account, groups: [group(.account)]))
    XCTAssertThrowsError(
      try rule(.zone, []).payload(owner: .account, accountID: account, groups: all))
    XCTAssertThrowsError(
      try rule(.account, [other]).payload(owner: .account, accountID: account, groups: all))
  }

  func testAllZonesInAccountCannotBecomeGlobal() throws {
    var z = rule(.zone, [])
    z.target = .accountZones
    let body = try z.payload(owner: .account, accountID: account, groups: [group(.zone)])
    let key = "com.cloudflare.api.account." + account
    XCTAssertEqual(body["resources"][key], ["com.cloudflare.api.account.zone.*": "*"])
    XCTAssertEqual(try TokenPolicy.decode(body, accountID: account).target, .accountZones)
    XCTAssertThrowsError(try TokenPolicy.decode(body, accountID: other))
    z.target = .everywhere
    XCTAssertThrowsError(try z.payload(owner: .account, accountID: account, groups: [group(.zone)]))
    let wide = try z.payload(owner: .user, accountID: account, groups: [group(.zone)])
    XCTAssertEqual(wide["resources"], ["com.cloudflare.api.account.zone.*": "*"])
  }

  func testIPAndDateRoundTripAndDeny() throws {
    var draft = TokenDraft()
    draft.name = "Pages deployments"
    var excluded = rule(.zone, [other])
    excluded.deny = true
    draft.policies = [excluded]
    let groups = [group(.zone)]
    func body() throws -> JSON {
      try draft.payload(
        owner: .user, accountID: account, groups: groups, now: Date(timeIntervalSince1970: 1))
    }
    XCTAssertThrowsError(try body())
    var all = rule(.zone, [])
    all.target = .accountZones
    draft.policies.insert(all, at: 0)
    draft.includeIPs = "192.0.2.0/24, 2001:db8::/32"
    draft.excludeIPs = "192.0.2.100/32"
    draft.starts = Date(timeIntervalSince1970: 90)
    draft.expires = Date(timeIntervalSince1970: 3600)
    let snapshot = try body()
    XCTAssertEqual(snapshot["policies"].items.last?["effect"], "deny")
    XCTAssertEqual(snapshot["condition"]["request_ip"]["in"].items.count, 2)
    draft = try TokenDraft(snapshot: snapshot, accountID: account)
    XCTAssertEqual(try body(), snapshot)
    draft.expires = draft.starts
    XCTAssertThrowsError(try body())
    draft.expires = nil
    draft.includeIPs = "192.0.2.1/33"
    XCTAssertThrowsError(try body())
    var unsupported = snapshot
    unsupported["condition"] = ["future-constraint": "preserve"]
    XCTAssertThrowsError(try TokenDraft(snapshot: unsupported, accountID: account))
  }

  private func makeClient(writes: Bool, _ reply: @escaping @Sendable (URLRequest) throws -> JSON)
    -> API
  {
    var api = API(accountID: account, secret: "isolated-fixture", allowWrites: writes)
    api.testReply = { request in (try JSONEncoder().encode(["result": reply(request)]), 200) }
    return api
  }

  func testCreateAndReadOnlyProtection() async throws {
    let group = group(.account)
    var draft = TokenDraft()
    draft.name = "test-refactor-deploy"
    draft.policies = [rule(.account, [account])]
    let path = "/client/v4/accounts/" + account + "/tokens"
    let api = makeClient(writes: true) { req in
      XCTAssertEqual(req.httpMethod, "POST")
      XCTAssertEqual(req.url?.path, path)
      let body = try JSON(data: XCTUnwrap(req.httpBody))
      XCTAssertEqual(Set(body.fields.keys), ["name", "policies"])
      return ["value": "ephemeral"]
    }
    let secret = try await TokenService(api: api, owner: .account).create(draft, groups: [group])
    XCTAssertEqual(secret, "ephemeral")
    let readOnly = makeClient(writes: false) { _ in
      XCTFail("Unexpected request")
      return .null
    }
    do {
      _ = try await TokenService(api: readOnly, owner: .account).create(draft, groups: [group])
      XCTFail("Read-only must reject a write")
    } catch let e as DeckError { XCTAssertEqual(e.en, DeckError.denied.en) }
  }

  func testRejectSelfAndConcurrentChanges() async throws {
    let id = other
    let previous: JSON = [
      "id": .string(id), "name": "test-refactor-old", "policies": [["id": "old"]],
    ]
    for current in [other, account] {
      let api = makeClient(writes: true) { req in
        XCTAssertEqual(req.httpMethod, "GET")
        if req.url?.path.hasSuffix("/verify") == true {
          return ["status": "active", "id": .string(current)]
        }
        XCTAssertNotEqual(current, id)
        return ["id": .string(id), "name": "test-refactor-new", "policies": [["id": "new"]]]
      }
      do {
        _ = try await TokenService(api: api, owner: .user).roll(previous)
        XCTFail("Unsafe roll")
      } catch let e as DeckError {
        XCTAssertTrue(
          current == id
            ? e.en.contains("different management token") : e.en == DeckError.conflict.en)
      }
    }
  }

  func testDisableRollAndRevokePreservePolicyAndScope() async throws {
    let id = other
    let active = account
    let token: JSON = [
      "id": .string(id), "name": "test-refactor-ci", "status": "active",
      "policies": [["effect": "allow"], ["effect": "deny"]],
      "condition": ["request_ip": ["in": ["192.0.2.0/24"]]],
    ]
    let api = makeClient(writes: true) { req in
      let path = try XCTUnwrap(req.url?.path)
      if path.hasSuffix("/verify") { return ["id": .string(active), "status": "active"] }
      let target = "/client/v4/user/tokens/" + id
      if path == target + "/value" {
        XCTAssertEqual(req.httpMethod, "PUT")
        return "rotated-fixture"
      }
      XCTAssertEqual(path, target)
      if req.httpMethod == "GET" { return token }
      if req.httpMethod == "DELETE" { return ["id": .string(id)] }
      let body = try JSON(data: XCTUnwrap(req.httpBody))
      XCTAssertEqual(req.httpMethod, "PUT")
      XCTAssertEqual(body["policies"], token["policies"])
      XCTAssertEqual(body["condition"], token["condition"])
      XCTAssertEqual(body["status"], "disabled")
      return ["id": .string(id), "status": "disabled"]
    }
    let service = TokenService(api: api, owner: .user)
    try await service.setEnabled(token, enabled: false)
    let secret = try await service.roll(token)
    XCTAssertEqual(secret, "rotated-fixture")
    try await service.revoke(token, confirmation: "test-refactor-ci")
  }
}
