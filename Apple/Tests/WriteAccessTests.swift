import XCTest

@testable import CFDeckCore

private actor PolicyStore {
  private var data = Data(#"{"rules":[]}"#.utf8)
  private(set) var writes: [String] = []

  func reply(_ request: URLRequest) throws -> (Data, Int) {
    guard
      request.url?.path.hasPrefix("/client/v4/accounts/acct/r2/buckets/test-refactor-assets/")
        == true
    else { throw DeckError.denied }
    switch request.httpMethod {
    case "GET": return (data, 200)
    case "PUT":
      guard let body = request.httpBody, case .array = try JSON(data: body)["rules"] else {
        throw DeckError.unexpected
      }
      data = body
    case "DELETE":
      guard request.url?.lastPathComponent == "cors" else { throw DeckError.denied }
      data = Data(#"{"rules":[]}"#.utf8)
    default: throw DeckError.denied
    }
    writes.append(request.httpMethod ?? "")
    return (Data("{}".utf8), 200)
  }
}

final class WriteAccessTests: XCTestCase {
  func testDedicatedTokenOnlyAndRevocation() throws {
    let token = Token(secret: "storage", products: [.r2, .pages], isDefault: false)
    var account = Account(
      label: "Office", accountID: String(repeating: "b", count: 32),
      tokens: [Token(secret: "default"), token],
      connections: [.r2: Connection(secret: "object", accessKey: "file")])
    let original = account
    let target = WriteTarget.token(token.id)
    let grant = WriteAccess(owner: account.id, target: target, enabled: false)
    account.writeAccess[target] = grant
    let api = try XCTUnwrap(account.api(.r2))
    XCTAssertThrowsError(
      try api.build("PUT", "/accounts/acct/r2/buckets/test-refactor-assets/cors"))
    try account.setWrites(true, for: target)
    grant.set(true)
    XCTAssertTrue(api.allowWrites)
    XCTAssertTrue(try XCTUnwrap(account.api(.pages)).allowWrites)
    XCTAssertEqual(account.api(.domains)?.allowWrites, false)
    XCTAssertEqual(account.writeFlags[.connection(.r2)], false)
    XCTAssertEqual(account.portable, original)
    let decoded = try JSONDecoder().decode(Account.self, from: JSONEncoder().encode(account))
    XCTAssertTrue(decoded.writeAccess.isEmpty)
    XCTAssertTrue(try XCTUnwrap(decoded.api(.r2)).allowWrites)
    grant.set(false)
    XCTAssertFalse(api.allowWrites)
    XCTAssertThrowsError(try account.setWrites(true, for: .token(UUID())))
    XCTAssertThrowsError(try account.setWrites(true, for: .connection(.resend)))
    try account.setWrites(true, for: .connection(.r2))
    XCTAssertEqual(account.withoutWriteFlags, original)
    account.tokens[1].secret = "rotated"
    XCTAssertNotEqual(account.withoutWriteFlags, original)
  }

  func testLocalAndRemoteDenialsAreDifferent() throws {
    let api = API(accountID: "acct", secret: "local", allowWrites: false)
    XCTAssertThrowsError(try api.build("DELETE", "/zones/zone")) {
      XCTAssertNil(($0 as? DeckError)?.status)
    }
    for code in [401, 403] {
      XCTAssertThrowsError(try api.validate(Data("{}".utf8), status: code)) {
        XCTAssertTrue($0.localizedDescription.contains("HTTP \(code)"))
      }
    }
  }

  func testRuleSetSaveConflictReadBackAndRemoval() async throws {
    for kind in ["cors", "lifecycle"] {
      let store = PolicyStore()
      let path = "/accounts/acct/r2/buckets/test-refactor-assets/" + kind
      var api = API(accountID: "acct", secret: "local", allowWrites: true)
      api.testReply = { try await store.reply($0) }
      let empty = try bucketFingerprint([])
      let first: [String: Any] = ["id": "test-refactor-first"]
      let second: [String: Any] = ["id": "test-refactor-second"]
      try await bucketSave(api, path, kind: kind, expected: empty, next: [first], english: true)
      do {
        try await bucketSave(api, path, kind: kind, expected: empty, next: [second], english: true)
        XCTFail("Accepted a stale snapshot")
      } catch { XCTAssertEqual((error as NSError).code, 409) }
      try await bucketSave(
        api, path, kind: kind, expected: bucketFingerprint([first]),
        next: [first, second], english: true)
      let persisted = try await bucketRules(api, path)
      XCTAssertEqual(
        persisted.compactMap { $0["id"] as? String },
        ["test-refactor-first", "test-refactor-second"])
      try await bucketSave(
        api, path, kind: kind, expected: bucketFingerprint(persisted), next: [], english: true)
      let writes = await store.writes
      XCTAssertEqual(writes, ["PUT", "PUT", kind == "cors" ? "DELETE" : "PUT"])
      let cleaned = try await bucketRules(api, path)
      XCTAssertTrue(cleaned.isEmpty)
    }
  }

  func testCORSOptionalFieldsAndMethodOrder() throws {
    let rule: [String: Any] = [
      "allowed": ["methods": ["GET", "HEAD"], "headers": []], "exposeHeaders": [String](),
    ]
    let reply: [String: Any] = ["allowed": ["methods": ["HEAD", "GET"]]]
    XCTAssertEqual(try bucketFingerprint([rule]), try bucketFingerprint([reply]))
    XCTAssertNotEqual(try bucketFingerprint([rule]), try bucketFingerprint([]))
  }
}
