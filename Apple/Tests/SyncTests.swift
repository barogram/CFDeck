import XCTest

@testable import CFDeckCore

final class SyncTests: XCTestCase {
  private let home = Account(
    label: "Studio", accountID: String(repeating: "a", count: 32),
    tokens: [Token(secret: "offline-fixture", writes: true)],
    connections: [.resend: Connection(secret: "mail-fixture", writes: true)],
    proxy: "http://localhost:8080")

  func testPortableRoundTripAndFileConflict() async throws {
    let fm = FileManager.default
    let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: url, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: url) }
    var profile = SyncProfile()
    XCTAssertThrowsError(try profile.validate())
    profile.enabled = true
    profile.folder = try url.bookmarkData(
      options: .minimalBookmark, includingResourceValuesForKeys: nil,
      relativeTo: nil)
    profile.key = SyncProfile.newKey()
    let empty = try await profile.read(proxy: "")
    XCTAssertNil(empty.bytes)
    try await profile.write([home], replacing: empty, proxy: "")
    let first = try await profile.read(proxy: "")
    let data = try XCTUnwrap(first.bytes)
    XCTAssertNil(data.range(of: Data("offline-fixture".utf8)))
    let plan = try SyncReview(profile: profile, local: [], snapshot: first)
    let imported = try plan.merge(useRemote: [:])
    XCTAssertFalse(imported.publish)
    XCTAssertEqual(imported.accounts, [home.portable])
    XCTAssertFalse(try XCTUnwrap(imported.accounts.first?.connections[.resend]?.writes))
    XCTAssertFalse(try XCTUnwrap(imported.accounts.first?.tokens.first?.writes))
    XCTAssertEqual(imported.accounts.first?.proxy, "")
    var changed = home
    changed.label = "Home"
    try await profile.write([changed], replacing: first, proxy: "")
    do {
      try await profile.write([home], replacing: first, proxy: "")
      XCTFail("Stale snapshot replaced a changed file")
    } catch is DeckError {}
    let latest = try await profile.read(proxy: "")
    XCTAssertEqual(try profile.decrypt(XCTUnwrap(latest.bytes)).first?.label, "Home")
    XCTAssertThrowsError(try profile.decrypt(Data(data.dropLast())))
    profile.key = SyncProfile.newKey()
    XCTAssertThrowsError(try profile.decrypt(data))
  }

  func testConflictChoiceLocalIdentityAndNoDeletion() throws {
    let profile = SyncProfile(enabled: true, key: SyncProfile.newKey())
    var changed = home
    changed.accountID = home.accountID.uppercased()
    changed.label = "Office"
    changed.id = UUID()
    let extra = Account(label: "Publishing", accountID: String(repeating: "c", count: 32))
    let snapshot = SyncProfile.Snapshot(bytes: try profile.encrypt([changed, extra]))
    let plan = try SyncReview(profile: profile, local: [home], snapshot: snapshot)
    XCTAssertEqual(plan.conflicts, [home])
    XCTAssertEqual(plan.download, [extra])
    XCTAssertThrowsError(try plan.merge(useRemote: [:]))
    let local = try plan.merge(useRemote: [home.id: false])
    XCTAssertTrue(local.publish)
    XCTAssertEqual(local.accounts, [home, extra])
    let remote = try plan.merge(useRemote: [home.id: true])
    XCTAssertFalse(remote.publish)
    XCTAssertEqual(remote.accounts.first?.id, home.id)
    XCTAssertEqual(remote.accounts.first?.label, "Office")
    XCTAssertEqual(remote.accounts.first?.proxy, home.proxy)
    XCTAssertEqual(remote.accounts.first?.tokens.first?.writes, false)
    XCTAssertThrowsError(
      try SyncReview(profile: profile, local: [home, changed], snapshot: snapshot))
    let upload = try SyncReview(profile: profile, local: [home], snapshot: .init())
    XCTAssertTrue(try upload.merge(useRemote: [:]).publish)
  }

  func testConditionalWebDAVAndLocalProfile() throws {
    var profile = SyncProfile(
      enabled: true, destination: .webDAV, server: "https://sync.example.org/DAV/team",
      user: "studio", password: "offline-fixture", key: SyncProfile.newKey())
    let req = try profile.webRequest()
    XCTAssertEqual(req.url?.path, "/DAV/team/CFDeck-v1.enc")
    XCTAssertEqual(req.httpMethod, "GET")
    XCTAssertNotNil(req.value(forHTTPHeaderField: "Authorization"))
    let create = try profile.webRequest(replacing: .init())
    XCTAssertEqual(create.httpMethod, "PUT")
    XCTAssertEqual(create.value(forHTTPHeaderField: "If-None-Match"), "*")
    let update = try profile.webRequest(replacing: .init(bytes: Data(), etag: "\"last\""))
    XCTAssertEqual(update.value(forHTTPHeaderField: "If-Match"), "\"last\"")
    for tag in [nil, "W/\"weak\"", "*", "\"a\"\r\n\"b\""] {
      XCTAssertThrowsError(try profile.webRequest(replacing: .init(bytes: Data(), etag: tag)))
    }
    let old = try JSONDecoder().decode(Workspace.self, from: Data(#"{"accounts":[]}"#.utf8))
    XCTAssertNil(old.syncProfile)
    let state = Workspace(accounts: [home], syncProfile: profile)
    XCTAssertEqual(
      try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(state)), state)
    for server in [
      "http://dav.example.org", "https://user@dav.example.org", "https://dav.example.org/?secret",
    ] {
      profile.server = server
      XCTAssertThrowsError(try profile.validate())
    }
  }
}
