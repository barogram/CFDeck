import XCTest

@testable import CFDeckCore

final class PagesBindingTests: XCTestCase {
  private var fixture: JSON {
    [
      "id": "project-id", "name": "notes", "build_config": ["build_command": "npm run build"],
      "deployment_configs": [
        "production": [
          "kv_namespaces": ["CACHE": ["namespace_id": "old-kv"]],
          "r2_buckets": ["UPLOADS": ["name": "uploads", "jurisdiction": "eu"]],
          "env_vars": ["PASSWORD": ["type": "secret_text"]], "compatibility_date": "2026-01-01",
        ],
        "preview": ["kv_namespaces": ["CACHE": ["namespace_id": "preview-kv"]], "env_vars": [:]],
      ],
    ]
  }

  func testAllTwelveBindingSchemasAndLocalizedFields() throws {
    XCTAssertEqual(PagesBindingKind.allCases.count, 12)
    for kind in PagesBindingKind.allCases {
      let values = Dictionary(uniqueKeysWithValues: kind.fields.map { ($0.key, "resource") })
      let payload = try kind.entry(values: values)
      XCTAssertEqual(Set(payload.fields.keys), Set(kind.fields.map(\.key)))
      XCTAssertFalse(kind.title(english: false).isEmpty)
      XCTAssertFalse(kind.title(english: true).isEmpty)
      if !kind.fields.contains(where: { $0.required }) { continue }
      XCTAssertThrowsError(try kind.entry(values: [:]))
      XCTAssertThrowsError(try kind.entry(values: ["unrecognized": "value"]))
    }
    XCTAssertEqual(try PagesBindingKind.browser.entry(values: [:]), [:])
    XCTAssertEqual(
      try PagesBindingKind.service.entry(values: ["service": "api"])["environment"], "production")
    XCTAssertEqual(try PagesBindingKind.r2.entry(values: ["name": "assets"])["jurisdiction"], .null)
  }

  func testCreateUpdateRenameDeleteWithoutRewritingOtherSettings() async throws {
    let store = PagesBindingsStore(project: fixture)
    let controls = client(store)
    var expected = fixture
    expected = try await controls.saveBinding(
      kind: .d1, environment: .production, originalName: nil,
      name: "DATABASE", value: ["id": "database-id"], expected: expected)
    XCTAssertEqual(
      expected["deployment_configs"]["production"]["d1_databases"]["DATABASE"]["id"], "database-id")
    expected = try await controls.saveBinding(
      kind: .d1, environment: .production, originalName: "DATABASE",
      name: "DATABASE", value: ["id": "new-id"], expected: expected)
    expected = try await controls.saveBinding(
      kind: .d1, environment: .production, originalName: "DATABASE",
      name: "DB", value: ["id": "new-id"], expected: expected)
    XCTAssertNil(expected["deployment_configs"]["production"]["d1_databases"].fields["DATABASE"])
    expected = try await controls.saveBinding(
      kind: .d1, environment: .production, originalName: "DB",
      name: "DB", value: nil, expected: expected)
    XCTAssertTrue(try PagesBindingKind.d1.entries(in: expected, environment: .production).isEmpty)
    XCTAssertEqual(
      expected["deployment_configs"]["preview"], fixture["deployment_configs"]["preview"])
    XCTAssertEqual(
      expected["deployment_configs"]["production"]["env_vars"],
      fixture["deployment_configs"]["production"]["env_vars"])
    let writes = await store.writes
    XCTAssertEqual(writes.count, 4)
    for patch in writes {
      XCTAssertEqual(Set(patch.fields.keys), ["deployment_configs"])
      XCTAssertEqual(Set(patch["deployment_configs"].fields.keys), ["production"])
      XCTAssertEqual(Set(patch["deployment_configs"]["production"].fields.keys), ["d1_databases"])
    }
  }

  func testPreviewAndEmptyBrowserBinding() async throws {
    let store = PagesBindingsStore(project: fixture)
    let controls = client(store)
    let after = try await controls.saveBinding(
      kind: .browser, environment: .preview, originalName: nil,
      name: "BROWSER", value: [:], expected: fixture)
    XCTAssertEqual(after["deployment_configs"]["preview"]["browsers"]["BROWSER"], [:])
    XCTAssertEqual(
      after["deployment_configs"]["production"], fixture["deployment_configs"]["production"])
  }

  func testConflictCollisionsReadonlyAndInvalidFieldsNeverWrite() async throws {
    for issue in [
      "conflict", "collision", "readonly", "identity", "invalid", "missing", "delete-other",
    ] {
      var live = fixture
      if issue == "conflict" {
        live["deployment_configs"]["production"]["kv_namespaces"] = [
          "CACHE": ["namespace_id": "changed"]
        ]
      }
      if issue == "identity" { live["id"] = "other-project" }
      let store = PagesBindingsStore(project: live)
      let controls = client(store, writes: issue != "readonly")
      do {
        let name = issue == "collision" ? "PASSWORD" : issue == "invalid" ? "bad name" : "OTHER"
        _ = try await controls.saveBinding(
          kind: .kv, environment: .production,
          originalName: issue == "missing" ? "MISSING" : issue == "collision" ? nil : "CACHE",
          name: name,
          value: issue == "delete-other" ? nil : ["namespace_id": "new-kv"], expected: fixture)
        XCTFail("Unexpected write for " + issue)
      } catch {}
      let writes = await store.writes
      XCTAssertTrue(writes.isEmpty, issue)
    }
  }

  func testReadbackRejectsDroppedSiblingAndDoesNotResubmit() async throws {
    let store = PagesBindingsStore(project: fixture, discardSibling: true)
    let controls = client(store)
    do {
      _ = try await controls.saveBinding(
        kind: .kv, environment: .production, originalName: "CACHE",
        name: "CACHE", value: ["namespace_id": "next"], expected: fixture)
      XCTFail("Expected changed sibling to be reported")
    } catch {}
    let writes = await store.writes
    XCTAssertEqual(writes.count, 1)
  }

  private func client(_ store: PagesBindingsStore, writes: Bool = true) -> PagesControls {
    var api = API(accountID: "account", secret: "fixture", allowWrites: writes)
    api.testReply = { try await store.reply($0) }
    return PagesControls(api: api, project: "/accounts/account/pages/projects/notes")
  }
}

private actor PagesBindingsStore {
  private var project: JSON
  private let discardSibling: Bool
  private(set) var writes: [JSON] = []
  init(project: JSON, discardSibling: Bool = false) {
    self.project = project
    self.discardSibling = discardSibling
  }

  func reply(_ request: URLRequest) throws -> (Data, Int) {
    guard request.url?.host == "api.cloudflare.com",
      request.url?.path == "/client/v4/accounts/account/pages/projects/notes"
    else { throw DeckError.denied }
    if request.httpMethod == "PATCH" {
      let patch = try JSON(data: XCTUnwrap(request.httpBody))
      guard Set(patch.fields.keys) == ["deployment_configs"],
        patch["deployment_configs"].fields.count == 1,
        let (environment, config) = patch["deployment_configs"].fields.first,
        ["production", "preview"].contains(environment), config.fields.count == 1,
        let (kind, entries) = config.fields.first, PagesBindingKind(rawValue: kind) != nil,
        !entries.fields.isEmpty
      else { throw DeckError.denied }
      writes.append(patch)
      var updated = project["deployment_configs"][environment]
      var bindings = updated[kind].fields
      for (name, value) in entries.fields {
        if value == .null { bindings[name] = nil } else { bindings[name] = value }
      }
      updated[kind] = .object(bindings)
      if discardSibling { updated["r2_buckets"] = [:] }
      var configs = project["deployment_configs"]
      configs[environment] = updated
      project["deployment_configs"] = configs
    } else if request.httpMethod != "GET" {
      throw DeckError.denied
    }
    let response: JSON = ["success": .bool(true), "result": project]
    return (try JSONEncoder().encode(response), 200)
  }
}
