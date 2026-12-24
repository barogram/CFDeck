import XCTest

@testable import CFDeckCore

final class ResourceDraftTests: XCTestCase {
  func testZoneCreationUsesSelectedAccount() throws {
    var draft = ResourceDraft(kind: .zones, row: nil, accountID: String(repeating: "a", count: 32))
    draft.set("name", "example.com")
    let payload = try draft.payload()
    XCTAssertEqual(payload["account"]["id"], .string(String(repeating: "a", count: 32)))
    XCTAssertEqual(payload["accountID"], .null)
  }
  func testPatchContainsOnlyEditedFields() throws {
    let row: JSON = [
      "id": "worker", "name": "old-name", "logpush": .bool(true),
      "observability": ["enabled": .bool(true)], "secret": "do-not-copy",
    ]
    var draft = ResourceDraft(kind: .workers, row: row, accountID: "")
    draft.set("name", "new-name")
    XCTAssertEqual(try draft.payload(), ["name": "new-name"])
  }
  func testSecretRequiresExplicitNewValue() throws {
    var draft = ResourceDraft(
      kind: .secrets, row: ["name": "ACCESS_TOKEN", "type": "secret_text"], accountID: "")
    XCTAssertThrowsError(try draft.payload())
    draft.set("text", "new-value")
    XCTAssertEqual(
      try draft.payload(), ["name": "ACCESS_TOKEN", "text": "new-value", "type": "secret_text"])
  }
  func testBucketDefaultClassAndNameValidation() throws {
    var draft = ResourceDraft(kind: .buckets, row: nil, accountID: "")
    draft.set("name", "bad name")
    XCTAssertThrowsError(try draft.payload())
    draft.set("name", "photo-library")
    XCTAssertEqual(try draft.payload()["storageClass"], "Standard")
  }
  func testJSONShapeAndExplicitClear() throws {
    var draft = ResourceDraft(
      kind: .pages,
      row: [
        "name": "photos", "production_branch": "main",
        "build_config": ["build_command": "npm run build"],
      ], accountID: "")
    draft.set("build_config", "[]")
    XCTAssertThrowsError(try draft.payload())
    draft.set("build_config", "")
    XCTAssertThrowsError(try draft.payload())
    draft.set("build_config", "{}")
    XCTAssertEqual(try draft.payload(), ["build_config": .object([:])])
  }
  func testGatewayAuthenticationCannotBeDisabledOnCreate() throws {
    var draft = ResourceDraft(kind: .gateways, row: nil, accountID: "")
    draft.set("id", "api-cache")
    draft.set("authentication", "false")
    XCTAssertThrowsError(try draft.payload())
  }
  func testBrokenGraphRejected() throws {
    XCTAssertThrowsError(
      try ResourceDraft.validateElements([
        ["id": "start", "type": "start", "outputs": ["next": ["elementId": "missing"]]]
      ]))
    try ResourceDraft.validateElements([
      ["id": "entry", "type": "start", "outputs": ["next": ["elementId": "end"]]],
      ["id": "end", "type": "end", "outputs": .object([:])],
    ])
  }
  func testAliasesRejectArbitraryFields() throws {
    var draft = ResourceDraft(kind: .aliases, row: nil, accountID: "")
    draft.set("name", "support")
    draft.set("models", "[{\"model\":\"a\",\"api_key\":\"bad\"}]")
    XCTAssertThrowsError(try draft.payload())
  }
}
