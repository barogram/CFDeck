import XCTest

@testable import CFDeckCore

final class ObjectCopyTests: XCTestCase {
  func testCopyReadsBackAndKeepsOriginal() async throws {
    let store = ObjectCopyStore()
    try await client(store).copy("old.txt", to: "new.txt", expectedETag: "\"old\"")
    let calls = await store.calls
    XCTAssertEqual(calls, ["HEAD new.txt", "PUT new.txt", "HEAD new.txt"])
    let keys = await store.keys
    XCTAssertEqual(keys, ["new.txt", "old.txt"])
  }

  func testDestinationMismatchNeverRemovesOriginal() async throws {
    let store = ObjectCopyStore(destinationChanged: true)
    do {
      try await client(store).copy("old.txt", to: "new.txt", expectedETag: "\"old\"")
      XCTFail("Expected destination mismatch")
    } catch {}
    let calls = await store.calls
    XCTAssertFalse(calls.contains { $0.hasPrefix("DELETE") })
  }

  func testExistingDestinationRejectsCopy() async throws {
    let store = ObjectCopyStore()
    do {
      try await client(store).copy("old.txt", to: "old.txt", expectedETag: "\"old\"")
      XCTFail("Expected collision")
    } catch {}
    let calls = await store.calls
    XCTAssertEqual(calls, ["HEAD old.txt"])
  }

  private func client(_ store: ObjectCopyStore) -> R2Client {
    var client = R2Client(
      credentials: ObjectCredentials(
        accountID: String(repeating: "a", count: 32),
        accessKey: "isolated", secretKey: "fixture", publicOrigin: "", allowWrites: true),
      bucket: "assets")
    client.testReply = { try await store.reply($0) }
    return client
  }
}

private actor ObjectCopyStore {
  private var objects = ["old.txt": "\"old\""]
  let sourceChanged: Bool
  let destinationChanged: Bool
  private(set) var calls: [String] = []
  var keys: [String] { objects.keys.sorted() }
  init(sourceChanged: Bool = false, destinationChanged: Bool = false) {
    self.sourceChanged = sourceChanged
    self.destinationChanged = destinationChanged
  }
  func reply(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
    let url = try XCTUnwrap(request.url)
    guard url.host?.hasSuffix(".r2.cloudflarestorage.com") == true else { throw DeckError.denied }
    let key = url.lastPathComponent
    guard ["old.txt", "new.txt"].contains(key) else { throw DeckError.denied }
    let method = request.httpMethod ?? ""
    calls.append(method + " " + key)
    var status = 200
    var body = Data()
    var headers: [String: String] = [:]
    switch method {
    case "HEAD":
      if let etag = objects[key] { headers["ETag"] = etag } else { status = 404 }
    case "PUT":
      guard key == "new.txt", objects[key] == nil,
        request.value(forHTTPHeaderField: "x-amz-copy-source-if-match") == "\"old\""
      else { throw DeckError.denied }
      objects[key] = destinationChanged ? "\"different\"" : "\"copy\""
      if sourceChanged { objects["old.txt"] = "\"updated\"" }
      body = Data("<CopyObjectResult><ETag>&quot;copy&quot;</ETag></CopyObjectResult>".utf8)
    case "DELETE":
      guard key == "old.txt", objects["new.txt"] != nil else { throw DeckError.denied }
      objects[key] = nil
      status = 204
    default: throw DeckError.denied
    }
    return (
      body,
      try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
    )
  }
}
