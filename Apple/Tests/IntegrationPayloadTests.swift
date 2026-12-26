import XCTest

@testable import CFDeckCore

final class IntegrationPayloadTests: XCTestCase {
  func testPangolinDomainIDsStayStringsAndRootDomainIsAllowed() throws {
    let result = try IntegrationPayload.prepare(
      fields: ["name", "domainId", "subdomain"],
      values: ["name": "Notes", "domainId": "domain-23", "subdomain": ""],
      path: "/org/home/public-resource", method: "PUT")
    XCTAssertEqual(result.body["domainId"] as? String, "domain-23")
    XCTAssertEqual(result.body["subdomain"] as? String, "")
    XCTAssertEqual(result.body["mode"] as? String, "http")
  }

  func testDeviceTagsAndRoutesCanBeCleared() throws {
    let clear = try IntegrationPayload.prepare(
      fields: ["tags", "routes"],
      values: ["tags": "", "routes": ""], path: "/device/one/tags", method: "POST")
    XCTAssertEqual(clear.body["tags"] as? [String], [])
    XCTAssertEqual(clear.body["routes"] as? [String], [])
    let tags = try IntegrationPayload.prepare(
      fields: ["tags"],
      values: ["tags": " tag:server \n\n tag:nas "], path: "/device/one/tags", method: "POST")
    XCTAssertEqual(tags.body["tags"] as? [String], ["tag:server", "tag:nas"])
    XCTAssertThrowsError(
      try IntegrationPayload.prepare(
        fields: ["tags"], values: ["tags": "server"],
        path: "/device/one/tags", method: "POST"))
  }

  func testBackendValidationAndTargetPath() throws {
    let result = try IntegrationPayload.prepare(
      fields: ["targetId", "siteId", "port", "method"],
      values: ["targetId": "20", "siteId": "3", "port": "8080", "method": "h2c"],
      path: "/target/{targetId}", method: "POST")
    XCTAssertEqual(result.path, "/target/20")
    XCTAssertNil(result.body["targetId"])
    XCTAssertEqual(result.body["siteId"] as? Int, 3)
    XCTAssertThrowsError(
      try IntegrationPayload.prepare(
        fields: ["port"], values: ["port": "65536"],
        path: "/target/20", method: "POST"))
  }

  func testMailScheduleRequiredWhenRescheduling() throws {
    XCTAssertThrowsError(
      try IntegrationPayload.prepare(
        fields: ["scheduled_at"], values: [:],
        path: "/emails/one", method: "PATCH"))
    let immediate = try IntegrationPayload.prepare(
      fields: ["scheduled_at"], values: [:],
      path: "/emails", method: "POST")
    XCTAssertNil(immediate.body["scheduled_at"])
  }

  func testTargetUpdateKeepsMandatoryFieldsAndOmitsUnchangedSettings() throws {
    let previous: [String: Any] = [
      "targetId": 20, "resourceId": 8, "siteId": 3, "ip": "nas.internal", "port": 8080,
      "method": "http", "enabled": true, "hcEnabled": true, "hcPath": "/health",
      "hcTimeout": 8, "priority": 2,
    ]
    let result = try IntegrationPayload.targetUpdate(
      ["siteId": 3, "ip": "nas.internal", "port": 8081, "method": "http"],
      expected: previous, current: previous, id: "20", resource: "8")
    XCTAssertEqual(Set(result.keys), ["siteId", "ip", "port"])
    XCTAssertEqual(result["port"] as? Int, 8081)
    XCTAssertNil(result["hcPath"])
    XCTAssertNil(result["enabled"])
    XCTAssertThrowsError(
      try IntegrationPayload.targetUpdate(
        ["siteId": 3, "ip": "nas.internal", "port": 8080],
        expected: previous, current: previous, id: "20", resource: "8"))
  }

  func testTargetConflictAndIdentityPreventWrites() throws {
    let previous: [String: Any] = [
      "targetId": 20, "resourceId": 8, "siteId": 3,
      "ip": "nas.internal", "hcPath": "/health",
    ]
    var current = previous
    current["hcPath"] = "/status"
    XCTAssertThrowsError(
      try IntegrationPayload.targetUpdate(
        ["port": 8081],
        expected: previous, current: current, id: "20", resource: "8"))
    XCTAssertThrowsError(
      try IntegrationPayload.targetUpdate(
        ["port": 8081],
        expected: previous, current: previous, id: "21", resource: "8"))
    XCTAssertThrowsError(
      try IntegrationPayload.targetUpdate(
        ["port": 8081],
        expected: previous, current: previous, id: "20", resource: "9"))
  }

  func testMutationReadbackUsesNamesRoutesAndNormalizedSchedule() {
    XCTAssertTrue(
      IntegrationPayload.observed(["givenName": "travel-mac"], matches: ["name": "travel-mac"]))
    XCTAssertTrue(
      IntegrationPayload.observed(
        ["enabledRoutes": ["192.168.1.0/24", "10.0.0.0/8"]],
        matches: ["routes": ["10.0.0.0/8", "192.168.1.0/24"]]))
    XCTAssertTrue(
      IntegrationPayload.observed(
        ["scheduled_at": "2026-12-27T10:00:00Z"],
        matches: ["scheduled_at": "2026-12-27T10:00:00.000Z"]))
    XCTAssertFalse(
      IntegrationPayload.observed(["tags": ["tag:nas"]], matches: ["tags": [] as [String]]))
    XCTAssertFalse(IntegrationPayload.observed(["enabled": false], matches: ["enabled": true]))
    XCTAssertFalse(IntegrationPayload.observed([:], matches: ["name": "travel-mac"]))
    XCTAssertTrue(
      IntegrationPayload.observed(
        ["name": "travel-mac.home.ts.net"],
        matches: ["name": "travel-mac"], deviceName: true))
    XCTAssertFalse(
      IntegrationPayload.observed(
        ["name": "travel-mac.other.ts.net"],
        matches: ["name": "travel-mac.home.ts.net"], deviceName: true))
  }

}
