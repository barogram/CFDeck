import XCTest

@testable import CFDeckCore

private let workerDraftRow: JSON = [
  "id": "worker-id", "name": "notes", "tags": ["blue"],
  "logpush": .bool(false),
  "observability": ["enabled": .bool(true), "logs": ["persist": .bool(true)]],
]

final class ResourceEditingTests: XCTestCase {
  func testListShortcutUsesScriptNameAndProjectName() {
    let api = API(accountID: "account-a", secret: "fixture", allowWrites: false)
    let worker = Endpoint(.workers, api: api)
    XCTAssertEqual(worker.shortcut(for: workerDraftRow)?.path, api.root + "/workers/scripts/notes/versions")
    XCTAssertNil(worker.shortcut(for: ["id": "worker-id"]))
    XCTAssertEqual(Endpoint(.scripts, api: api).shortcut(for: ["id": "reports"])?.path,
      api.root + "/workers/scripts/reports/versions")
    XCTAssertEqual(Endpoint(.pages, api: api).shortcut(for: ["id": "a", "name": "docs"])?.path,
      api.root + "/pages/projects/docs/deployments")
    XCTAssertEqual(Endpoint(.gateways, api: api).shortcut(for: ["id": "summary"])?.path,
      api.root + "/ai-gateway/gateways/summary/logs")
  }

  func testEveryResourceActionHasFieldsAndLocalizedLabels() {
    for kind in Resource.allCases {
      for editing in [true, false] where (editing ? kind.update : kind.create) != nil {
        let draft = ResourceDraft(kind: kind, row: editing ? [:] : nil, accountID: "fixture")
        XCTAssertFalse(draft.fields.isEmpty, kind.rawValue)
        XCTAssertEqual(Set(draft.fields.map(\.key)).count, draft.fields.count)
        for field in draft.fields {
          XCTAssertFalse(field.en.isEmpty || field.zh.isEmpty)
          XCTAssertNotEqual(field.key, field.zh)
        }
      }
    }
    XCTAssertEqual(Resource.workers.fieldName("name").0, "Worker 名称")
    XCTAssertEqual(Resource.pages.fieldName("name").0, "Pages 项目名称")
    XCTAssertEqual(Resource.buckets.fieldName("name").0, "存储桶名称")
    XCTAssertEqual(Resource.workers.singular.1, "Worker")
  }

  func testRenameDoesNotResetNestedConfiguration() throws {
    var draft = ResourceDraft(kind: .workers, row: workerDraftRow, accountID: "fixture")
    XCTAssertThrowsError(try draft.payload())
    draft.set("name", "notes-api")
    XCTAssertEqual(try draft.payload(), ["name": "notes-api"])
    draft.set("name", "notes")
    XCTAssertThrowsError(try draft.payload())
    draft.set("name", "-bad")
    XCTAssertThrowsError(try draft.payload())
    draft.set("name", "notes")
    draft.set("tags", "blue\ngreen")
    XCTAssertEqual(try draft.payload(), ["tags": ["blue", "green"]])
    draft.set("tags", "")
    XCTAssertEqual(try draft.payload(), ["tags": []])
    draft.set("tags", "blue\nblue")
    XCTAssertThrowsError(try draft.payload())
  }

  func testRenameUsesStableIdentityAndChecksNewName() async throws {
    for scenario in ["saved", "stale", "unverified", "wrongID", "pages"] {
      let fixture = ResourceReplies(scenario)
      var api = API(accountID: "fixture", secret: "local-fixture", allowWrites: true)
      api.testReply = { try await fixture.reply($0) }
      let endpoint = Endpoint(scenario == "pages" ? .pages : .workers, api: api)
      do {
        let note = try await endpoint.change(workerDraftRow, payload: ["name": "notes-api"])
        XCTAssertEqual(note != nil, ["unverified", "wrongID"].contains(scenario))
        XCTAssertNotEqual(scenario, "stale")
      } catch let conflict as DeckError {
        XCTAssertEqual(scenario, "stale")
        XCTAssertEqual(conflict.zh, DeckError.conflict.zh)
      }
      let calls = await fixture.calls
      if scenario == "pages" {
        XCTAssertEqual(calls, ["GET notes", "PATCH notes", "GET notes-api"])
      } else if scenario == "stale" {
        XCTAssertEqual(calls, ["GET worker-id"])
      } else {
        XCTAssertEqual(calls, ["GET worker-id", "PATCH worker-id", "GET worker-id"])
      }
    }
  }

  func testLogRatingOnlyChangesExplicitFields() throws {
    var draft = ResourceDraft(
      kind: .logs, row: ["id": "one", "score": .number(60)], accountID: "fixture")
    draft.set("feedback", "-1")
    XCTAssertEqual(try draft.payload(), ["feedback": .number(-1)])
    draft.set("score", "")
    XCTAssertEqual(try draft.payload().fields["score"], JSON.null)
    draft.set("score", "101")
    XCTAssertThrowsError(try draft.payload())
    draft.set("score", "0")
    draft.set("feedback", "0.5err")
    XCTAssertThrowsError(try draft.payload())
    draft.set("feedback", "1.1")
    XCTAssertThrowsError(try draft.payload())
    XCTAssertFalse(Resource.logs.canDelete)
  }

  func testGatewayAndWorkerDomainScoping() async throws {
    var api = API(accountID: "fixture", secret: "local-fixture", allowWrites: true)
    api.testReply = { req in
      XCTAssertEqual(req.httpMethod, "GET")
      XCTAssertNil(req.url?.query)
      let response: JSON = [
        "success": .bool(true), "result": [["hostname": "cdn.example.org", "service": "media"]],
      ]
      return (try JSONEncoder().encode(response), 200)
    }
    let endpoint = Endpoint(.workerDomains, api: api, parent: "notes")
    XCTAssertEqual(endpoint.query["service"], "notes")
    do {
      try await endpoint.change(nil, payload: ["hostname": "cdn.example.org", "service": "notes"])
      XCTFail("Must block takeover of a domain attached to a different Worker")
    } catch let issue as DeckError { XCTAssertTrue(issue.zh.contains("已存在")) }
    var draft = ResourceDraft(kind: .gatewayDomains, row: nil, accountID: "fixture")
    draft.set("domain", "ai.example.org")
    draft.set("zone_id", "short")
    XCTAssertThrowsError(try draft.payload())
    draft.set("zone_id", String(repeating: "a", count: 32))
    XCTAssertEqual(try draft.payload()["domain"], "ai.example.org")
    let gateway = Endpoint(.gatewayDomains, api: api, parent: "/gateways/weather")
    XCTAssertEqual(
      try gateway.itemPath(["hostname": "ai.example.org"]),
      "/gateways/weather/custom-domains/ai.example.org")
  }

  func testVariablesDoNotOverwriteSecretsOrOtherBindings() throws {
    let original: JSON = [
      "env": ["CACHE": ["type": "plain_text", "text": "short"], "AUTH": ["type": "secret_text"]],
      "bindings": [["name": "ASSETS", "type": "r2_bucket"]],
    ]
    let patch = try WorkerVersions.variablePatch(
      "CACHE", text: "long", expected: original, adding: false)
    XCTAssertEqual(patch, ["env": ["CACHE": ["type": "plain_text", "text": "long"]]])
    XCTAssertEqual(
      try WorkerVersions.variablePatch("CACHE", text: nil, expected: original, adding: false),
      ["env": ["CACHE": .null]])
    for key in ["AUTH", "ASSETS", "BAD NAME", "0key"] {
      XCTAssertThrowsError(
        try WorkerVersions.variablePatch(key, text: "wrong", expected: original, adding: true))
      XCTAssertThrowsError(
        try WorkerVersions.variablePatch(key, text: nil, expected: original, adding: false))
    }
  }

  func testVersionCreationNeverDeploysAndReadbackConfirmsVariable() async throws {
    for initial in [true, false] {
      let fixture = ResourceReplies(initial ? "new" : "variable")
      var api = API(accountID: "fixture", secret: "local-fixture", allowWrites: true)
      api.testReply = { try await fixture.reply($0) }
      let store = WorkerVersions(
        endpoint: Endpoint(.versions, api: api, parent: "/workers/scripts/notes"))
      XCTAssertEqual(store.name, "notes")
      let original: JSON? = initial ? nil : ["id": "old"]
      let body: JSON =
        try initial
        ? WorkerVersions.moduleBody(
          data: Data("export default {}".utf8), message: "Upload", expected: nil)
        : WorkerVersions.variablePatch("CACHE", text: "long", expected: ["id": "old"], adding: true)
      let saved = try await store.create(expected: original, body: body)
      XCTAssertEqual(saved["id"], "new")
      let calls = await fixture.calls
      XCTAssertEqual(
        calls,
        initial
          ? ["GET versions", "POST versions", "GET new"]
          : ["GET versions", "GET latest", "PATCH latest", "GET new"])
    }
  }

  func testVersionInUseCannotBeDeleted() async throws {
    let id = UUID().uuidString
    var api = API(accountID: "fixture", secret: "local-fixture", allowWrites: true)
    api.testReply = { req in
      XCTAssertEqual(req.httpMethod, "GET")
      let result: JSON =
        req.url?.lastPathComponent == id
        ? ["id": .string(id)] : ["deployments": [["versions": [["version_id": .string(id)]]]]]
      return (
        try JSONEncoder().encode(JSON.object(["success": .bool(true), "result": result])), 200
      )
    }
    do {
      try await WorkerVersions(api: api, name: "notes").delete(id: id, confirmation: id)
      XCTFail("Never remove a live version")
    } catch let issue as DeckError { XCTAssertTrue(issue.zh.contains("部署中")) }
  }

  func testManagedDomainRefusesStaleStateAndReadsBack() async throws {
    let fixture = ResourceReplies("managed")
    var api = API(accountID: "fixture", secret: "local-fixture", allowWrites: true)
    api.testReply = { try await fixture.reply($0) }
    let domain = ManagedDomain(api: api, bucket: "assets")
    let initial = try await domain.read()
    let saved = try await domain.toggle(initial)
    XCTAssertEqual(saved["enabled"], .bool(true))
    do {
      _ = try await domain.toggle(initial)
      XCTFail("Outdated access setting")
    } catch let issue as DeckError { XCTAssertEqual(issue.zh, DeckError.conflict.zh) }
    let calls = await fixture.calls
    XCTAssertEqual(calls.filter { $0 == "PUT managed" }.count, 1)
  }
}

private actor ResourceReplies {
  var calls: [String] = []
  let scenario: String
  init(_ scenario: String) { self.scenario = scenario }
  func reply(_ req: URLRequest) throws -> (Data, Int) {
    let url = try XCTUnwrap(req.url)
    let method = try XCTUnwrap(req.httpMethod)
    calls.append(method + " " + url.lastPathComponent)
    var result = workerDraftRow
    switch scenario {
    case "managed":
      result = ["domain": "cdn.example.org", "enabled": .bool(calls.contains("PUT managed"))]
    case "new", "variable":
      if method != "GET" {
        XCTAssertEqual(url.query, "deploy=false")
        result = ["id": "new"]
      } else if url.lastPathComponent == "versions" {
        result = scenario == "new" ? [] : [["id": "old"]]
      } else if url.lastPathComponent == "latest" {
        result = ["id": "old"]
      } else {
        result = ["id": "new", "env": ["CACHE": ["type": "plain_text", "text": "long"]]]
      }
    default:
      if method == "PATCH" {
        XCTAssertEqual(try JSON(data: XCTUnwrap(req.httpBody)), ["name": "notes-api"])
      }
      if scenario == "stale" { result["name"] = "renamed-elsewhere" }
      if calls.count > 1 && scenario != "unverified" { result["name"] = "notes-api" }
      if calls.count > 2 && scenario == "wrongID" { result["id"] = "other-id" }
    }
    let response: JSON = ["result": result, "success": .bool(true)]
    return (try JSONEncoder().encode(response), 200)
  }
}
