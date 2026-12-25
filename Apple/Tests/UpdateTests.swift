import CryptoKit
import XCTest
@testable import CFDeckCore

final class UpdateTests: XCTestCase {
  private let data = Data("release".utf8)
  private var update: SoftwareUpdate {
    SoftwareUpdate(version: "0.0.10", size: data.count,
      digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
  }

  private func release(_ tag: String = "v0.0.10", proof: Bool = true, preview: Bool = false) throws -> Data {
    let name = "CFDeck-0.0.10-macOS-arm64.dmg"
    var assets: [[String: Any]] = [["name": name, "size": data.count, "digest": "sha256:" + update.digest]]
    if proof { assets.append(["name": name + ".sig", "size": 64]) }
    return try JSONSerialization.data(withJSONObject: [
      "tag_name": tag, "draft": false, "prerelease": preview, "assets": assets
    ] as [String: Any])
  }

  func testStableUpgradeOnly() throws {
    XCTAssertEqual(try SoftwareUpdate.parse(release(), current: "0.0.9"), update)
    XCTAssertNil(try SoftwareUpdate.parse(release(), current: "0.0.10"))
    XCTAssertNil(try SoftwareUpdate.parse(release(), current: "0.1.0"))
    XCTAssertThrowsError(try SoftwareUpdate.parse(release(proof: false), current: "0.0.1"))
    XCTAssertThrowsError(try SoftwareUpdate.parse(release(preview: true), current: "0.0.1"))
    for tag in ["v1.00.1", "v1.2.3/abc", "v0.1", "v0.0.10-rc"] {
      XCTAssertThrowsError(try SoftwareUpdate.parse(release(tag), current: "0.0.9"))
    }
  }

  func testUpdateSignatureAndFile() throws {
    let signer = Curve25519.Signing.PrivateKey()
    let signature = try signer.signature(for: update.signedMessage)
    let key = signer.publicKey.rawRepresentation.base64EncodedString()
    try update.verifySignature(signature, key: key)
    XCTAssertThrowsError(try update.verifySignature(signature))
    let other = SoftwareUpdate(version: "1.0.0", size: data.count, digest: update.digest)
    XCTAssertThrowsError(try other.verifySignature(signature, key: key))
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try data.write(to: file)
    try update.verifyFile(file)
    try Data("changed".utf8).write(to: file)
    XCTAssertThrowsError(try update.verifyFile(file))
  }

  func testCheckIntervalAndRedirects() {
    let last = Date()
    XCTAssertFalse(SoftwareUpdate.shouldCheck(enabled: false, lastAttempt: nil))
    XCTAssertTrue(SoftwareUpdate.shouldCheck(enabled: true, lastAttempt: nil))
    XCTAssertFalse(SoftwareUpdate.shouldCheck(enabled: true, lastAttempt: last, now: last.addingTimeInterval(86399)))
    XCTAssertTrue(SoftwareUpdate.shouldCheck(enabled: true, lastAttempt: last, now: last.addingTimeInterval(86400)))
    XCTAssertTrue(UpdateRedirect.allowed(URL(string: "https://release-assets.githubusercontent.com/file")!))
    for value in ["http://github.com/file", "https://github.com.example.org", "https://a@github.com", "https://github.com:80"] {
      XCTAssertFalse(UpdateRedirect.allowed(URL(string: value)!))
    }
  }
}
