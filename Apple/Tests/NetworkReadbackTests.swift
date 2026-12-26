import XCTest

@testable import CFDeckCore

final class NetworkReadbackTests: XCTestCase {
  func testClearingRouteNetworkResolvesDefaultWhileOmittedPatchPreservesNetwork() throws {
    let defaultID = "f70ff985-a4ef-4643-bbbc-4a0ed4fc8415"
    let customID = "f70ff985-a4ef-4643-bbbc-4a0ed4fc8416"
    let clear: JSON = ["virtual_network_id": "", "comment": "Home"]
    XCTAssertEqual(
      try TunnelObjectChange.body(clear, network: false, defaultID: defaultID)[
        "virtual_network_id"], .string(defaultID))
    XCTAssertThrowsError(try TunnelObjectChange.body(clear, network: false, defaultID: nil))
    let custom: JSON = ["virtual_network_id": .string(customID)]
    XCTAssertEqual(
      try TunnelObjectChange.body(custom, network: false, defaultID: defaultID), custom)
    let omitted: JSON = ["comment": "Office"]
    XCTAssertEqual(try TunnelObjectChange.body(omitted, network: false, defaultID: nil), omitted)
    XCTAssertEqual(try TunnelObjectChange.body(omitted, network: true, defaultID: nil), omitted)
  }

  func testAccessReadbackAcceptsAddedServerMetadataAndDetectsChangedRules() {
    let expected: JSON = [
      "name": "Private console",
      "policies": [["name": "Household", "include": [["email": ["email": "owner@example.org"]]]]],
    ]
    var actual = expected
    actual["id"] = "issued-app-id"
    var policy = actual["policies"].items[0]
    policy["id"] = "issued-policy-id"
    actual["policies"] = .array([policy])
    XCTAssertTrue(AccessReadback.contains(actual, expected: expected))
    policy["include"] = [["everyone": .object([:])]]
    actual["policies"] = .array([policy])
    XCTAssertFalse(AccessReadback.contains(actual, expected: expected))
    actual["policies"] = []
    XCTAssertFalse(AccessReadback.contains(actual, expected: expected))
  }
}
