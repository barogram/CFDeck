import XCTest

@testable import CFDeckCore

final class CoreTests: XCTestCase {
  let accountID = String(repeating: "1", count: 32)
  func account(_ name: String = "Workspace") -> Account {
    Account(label: name, accountID: accountID, tokens: [Token(secret: "fixture-token")])
  }
  func isolatedStore() throws -> LocalStore {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "cfdeck-unit-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    return LocalStore(directory: url)
  }
  func testAccountValidationRejectsMalformedIdentity() throws {
    var item = account()
    XCTAssertNoThrow(try item.validate())
    item.accountID = "invalid"
    XCTAssertThrowsError(try item.validate())
    item = account("")
    XCTAssertThrowsError(try item.validate())
    item = account()
    item.tokens[0].secret = "newline\nsecret"
    XCTAssertThrowsError(try item.validate())
  }
  func testTokenScopeAndDedicatedPriority() throws {
    var item = account()
    item.tokens[0].allFeatures = false
    item.tokens[0].products = [.domains, .tunnel]
    item.tokens.append(
      Token(
        label: "Tunnels", secret: "dedicated", writes: true, products: [.tunnel], isDefault: false))
    XCTAssertEqual(item.token(for: .domains)?.secret, "fixture-token")
    XCTAssertEqual(item.token(for: .tunnel)?.secret, "dedicated")
    XCTAssertNil(item.token(for: .workers))
    XCTAssertEqual(item.api(.tunnel)?.allowWrites, true)
    XCTAssertNoThrow(try item.validate())
  }
  func testDuplicateDedicatedAndDefaultTokensRejected() {
    var item = account()
    item.tokens.append(Token(secret: "other-default"))
    XCTAssertThrowsError(try item.validate())
    item = account()
    item.tokens += [
      Token(secret: "one", products: [.domains], isDefault: false),
      Token(secret: "two", products: [.domains], isDefault: false),
    ]
    XCTAssertThrowsError(try item.validate())
  }
  func testWorkspaceSwitchAndFallback() {
    let first = account()
    let second = account("Another")
    var workspace = Workspace(accounts: [first, second], selected: second.id)
    XCTAssertEqual(workspace.active?.id, second.id)
    workspace.accounts.removeLast()
    XCTAssertEqual(workspace.active?.id, first.id)
    workspace.accounts = []
    XCTAssertNil(workspace.active)
  }
  func testEncryptedRestartAndPrivatePermissions() throws {
    let store = try isolatedStore()
    let workspace = Workspace(accounts: [account()], selected: nil)
    try store.save(workspace)
    let sealed = try Data(contentsOf: store.directory.appendingPathComponent("accounts.enc"))
    XCTAssertNil(String(data: sealed, encoding: .utf8)?.range(of: "fixture-token"))
    let reopened = LocalStore(directory: store.directory)
    XCTAssertEqual(try reopened.load(), workspace)
    for name in ["accounts.enc", "device.key"] {
      let mode =
        try FileManager.default.attributesOfItem(
          atPath: store.directory.appendingPathComponent(name).path)[.posixPermissions] as? NSNumber
      XCTAssertEqual(mode?.intValue, 0o600)
    }
    let mode =
      try FileManager.default.attributesOfItem(atPath: store.directory.path)[.posixPermissions]
      as? NSNumber
    XCTAssertEqual(mode?.intValue, 0o700)
    try store.save(workspace)
    XCTAssertNotEqual(
      sealed, try Data(contentsOf: store.directory.appendingPathComponent("accounts.enc")))
  }
  func testTamperingAndMissingKeyDoNotOverwriteSavedData() throws {
    let store = try isolatedStore()
    try store.save(Workspace(accounts: [account()]))
    let dataURL = store.directory.appendingPathComponent("accounts.enc")
    let keyURL = store.directory.appendingPathComponent("device.key")
    var original = try Data(contentsOf: dataURL)
    original[original.count - 1] ^= 1
    try original.write(to: dataURL)
    XCTAssertThrowsError(try store.load())
    XCTAssertEqual(try Data(contentsOf: dataURL), original)
    try FileManager.default.removeItem(at: keyURL)
    XCTAssertThrowsError(try store.save(Workspace(accounts: [account()])))
    XCTAssertEqual(try Data(contentsOf: dataURL), original)
  }
  func testPermissionAndSymbolicLinkRejection() throws {
    let store = try isolatedStore()
    try store.save(Workspace(accounts: [account()]))
    let key = store.directory.appendingPathComponent("device.key")
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: key.path)
    XCTAssertThrowsError(try store.load())
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.path)
    let original = store.directory.appendingPathComponent("original.key")
    try FileManager.default.moveItem(at: key, to: original)
    try FileManager.default.createSymbolicLink(at: key, withDestinationURL: original)
    XCTAssertThrowsError(try store.load())
  }
  func testDamagedStoreReportsReadableFailure() throws {
    let store = try isolatedStore()
    try store.save(Workspace(accounts: [account()]))
    let url = store.directory.appendingPathComponent("accounts.enc")
    try Data([1, 2, 3]).write(to: url)
    XCTAssertThrowsError(try store.load()) { error in
      XCTAssertTrue(error is DeckError)
      XCTAssertFalse(error.localizedDescription.contains("fixture-token"))
    }
  }
  func testEnvironmentOverridesBothConfigFiles() throws {
    let store = try isolatedStore()
    let external = store.directory.appendingPathComponent("external.json")
    try JSONEncoder().encode(Seed(accountID: accountID, token: "external")).write(to: external)
    try JSONEncoder().encode(Seed(accountID: accountID, token: "local")).write(to: store.configURL)
    let seed = try store.seed(
      environment: ["CF_ACCOUNT_ID": accountID, "CF_API_TOKEN": "env", "CF_ALLOW_WRITES": "1"],
      external: external)
    XCTAssertEqual(seed?.token, "env")
    XCTAssertEqual(seed?.allowWrites, true)
    XCTAssertEqual(try store.seed(environment: [:], external: external)?.token, "external")
    XCTAssertEqual(try store.seed(environment: [:], external: nil)?.token, "local")
  }
  func testPartialEnvironmentFallsBackToConfigAndImportFormats() throws {
    let store = try isolatedStore()
    try Data(
      "{\"CF_ACCOUNT_ID\":\"\(accountID)\",\"CF_API_TOKEN\":\"manual\",\"CF_ALLOW_WRITES\":\"1\"}"
        .utf8
    ).write(to: store.configURL)
    let seed = try store.seed(environment: ["CF_ACCOUNT_ID": accountID], external: nil)
    XCTAssertEqual(seed?.token, "manual")
    XCTAssertEqual(seed?.allowWrites, true)
    XCTAssertEqual(try store.importSeed(store.configURL), seed)
    try Data("{}".utf8).write(to: store.configURL)
    XCTAssertThrowsError(try store.importSeed(store.configURL))
  }
  func testUnchangedExternalConfigPreservesUserChangesAndRotationKeepsScope() throws {
    let store = try isolatedStore()
    let seed = Seed(accountID: accountID, token: "initial")
    var workspace = try store.applying(seed, to: Workspace())
    let id = workspace.accounts[0].id
    workspace.accounts[0].label = "My label"
    workspace.accounts[0].tokens[0].allFeatures = false
    workspace.accounts[0].tokens[0].products = [.domains]
    workspace.accounts[0].tokens.append(
      Token(secret: "network", products: [.tunnel], isDefault: false))
    let unchanged = try store.applying(seed, to: workspace)
    XCTAssertEqual(unchanged, workspace)
    let next = try store.applying(Seed(accountID: accountID, token: "rotated"), to: workspace)
    XCTAssertEqual(next.accounts[0].id, id)
    XCTAssertEqual(next.accounts[0].label, "My label")
    XCTAssertEqual(next.accounts[0].tokens[0].products, [.domains])
    XCTAssertEqual(next.accounts[0].tokens[0].secret, "rotated")
    XCTAssertEqual(next.accounts[0].tokens[1].secret, "network")
  }
}
