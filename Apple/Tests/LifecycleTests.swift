import XCTest

@testable import CFDeckCore

// 测试后端仅接受本次创建的一个项目，拒绝网络和任何与该项目无关的写入。
private actor Projects {
  let name = "test-refactor-" + UUID().uuidString.lowercased()
  let account = String(repeating: "a", count: 32)
  var created: JSON?
  func respond(_ request: URLRequest) throws -> (Data, Int) {
    let collection = "/client/v4/accounts/" + account + "/pages/projects"
    guard let url = request.url, url.host == "api.cloudflare.com" else { throw DeckError.denied }
    var value: JSON = .null
    if url.path == collection {
      if request.httpMethod == "POST" {
        let input = try JSON(data: request.httpBody ?? Data())
        guard created == nil, name.hasPrefix("test-refactor-"), input["name"].string == name else {
          throw DeckError.denied
        }
        value = input
        value["id"] = "temporary"
        created = value
      } else {
        guard request.httpMethod == "GET", url.query?.contains("per_page=10") == true else {
          throw DeckError.unexpected
        }
        value = .array(created.map { [$0] } ?? [])
      }
    } else {
      guard url.path == collection + "/" + name, let item = created,
        item["name"].string == name, item["id"].string == "temporary"
      else { throw DeckError.denied }
      value = item
      switch request.httpMethod {
      case "GET": break
      case "PATCH":
        let input = try JSON(data: request.httpBody ?? Data())
        guard Set(input.fields.keys) == ["production_branch"] else { throw DeckError.denied }
        value["production_branch"] = input["production_branch"]
        created = value
      case "DELETE": created = nil
      default: throw DeckError.denied
      }
    }
    let response: JSON = ["success": .bool(true), "result": value]
    return (try JSONEncoder().encode(response), 200)
  }
}

final class LifecycleTests: XCTestCase {
  func testCreateReadUpdateConflictDeleteAndVerifyCleanup() async throws {
    let store = Projects()
    var api = API(accountID: store.account, secret: "fixture", allowWrites: true)
    api.testReply = { request in try await store.respond(request) }
    let endpoint = Endpoint(.pages, api: api)
    var draft = ResourceDraft(kind: .pages, row: nil, accountID: store.account)
    draft.set("name", store.name)
    try await endpoint.change(nil, payload: draft.payload())
    let first = try await endpoint.page()
    let item = try XCTUnwrap(first.rows.first)
    XCTAssertEqual(item["name"].string, store.name)
    XCTAssertEqual(item["id"].string, "temporary")
    var edits = ResourceDraft(kind: .pages, row: item, accountID: store.account)
    edits.set("production_branch", "next")
    try await endpoint.change(item, payload: edits.payload())
    do {
      try await endpoint.remove(item, confirmation: store.name)
      XCTFail("stale state")
    } catch let error as DeckError { XCTAssertEqual(error.en, DeckError.conflict.en) }
    let updated = try await endpoint.page()
    let current = try XCTUnwrap(updated.rows.first)
    XCTAssertEqual(current["production_branch"].string, "next")
    do {
      try await endpoint.remove(current, confirmation: "wrong")
      XCTFail("missing confirmation")
    } catch let error as DeckError { XCTAssertEqual(error.en, DeckError.denied.en) }
    try await endpoint.remove(current, confirmation: store.name)
    let last = try await endpoint.page()
    XCTAssertTrue(last.rows.isEmpty)
  }
  func testNoCrossAccountCreationOrImplicitReplacement() async throws {
    var api = API(
      accountID: String(repeating: "a", count: 32), secret: "fixture", allowWrites: true)
    api.testReply = { request in
      guard request.httpMethod == "GET" else {
        XCTFail("unexpected write")
        throw DeckError.denied
      }
      let response: JSON = ["result": [["name": "ORIGIN"]]]
      return (try JSONEncoder().encode(response), 200)
    }
    do {
      try await Endpoint(.zones, api: api).change(nil, payload: ["account": ["id": "other"]])
      XCTFail("wrong account")
    } catch let error as DeckError { XCTAssertEqual(error.en, DeckError.conflict.en) }
    do {
      try await Endpoint(.secrets, api: api, parent: "/workers/scripts/project").change(
        nil, payload: ["name": "ORIGIN"])
      XCTFail("replacement")
    } catch let error as DeckError { XCTAssertTrue(error.en.contains("already exists")) }
  }

  func testGatewayConcurrentPolicyChangeIsNeverOverwritten() async throws {
    let saved: JSON = ["id": "edge", "cache_ttl": .number(60)]
    for change: JSON in [
      ["byok_only": .bool(true)], ["zdr": .bool(true)], ["modified_at": "later"],
      ["spend_limits": [["amount": .number(10)]]],
    ] {
      var api = API(
        accountID: String(repeating: "b", count: 32), secret: "fixture", allowWrites: true)
      api.testReply = { request in
        guard request.httpMethod == "GET" else {
          XCTFail("unexpected PUT")
          throw DeckError.denied
        }
        let latest = JSON.object(saved.fields.merging(change.fields) { _, new in new })
        return (try JSONEncoder().encode(JSON.object(["result": latest])), 200)
      }
      do {
        try await Endpoint(.gateways, api: api).change(saved, payload: ["cache_ttl": .number(0)])
        XCTFail("policy conflict")
      } catch let error as DeckError { XCTAssertEqual(error.en, DeckError.conflict.en) }
    }
  }

  func testMailConflictsFailClosed() throws {
    let mx: JSON = ["name": "@", "type": "MX", "content": "route1.mx.cloudflare.net"]
    let existing: JSON = [
      "name": "example.org", "type": "MX", "content": "route1.mx.cloudflare.net.",
    ]
    let external: JSON = [
      "name": "example.org", "type": "TXT", "content": "v=spf1 include:example.com -all",
    ]
    XCTAssertThrowsError(
      try MailDNS(enabled: false, required: [], current: []).conflicts(in: "example.org"))
    XCTAssertFalse(
      try MailDNS(enabled: false, required: [mx], current: [existing]).conflicts(in: "example.org"))
    XCTAssertTrue(
      try MailDNS(enabled: false, required: [mx], current: [existing, external]).conflicts(
        in: "example.org"))
  }
}
