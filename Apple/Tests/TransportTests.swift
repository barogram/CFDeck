import XCTest

@testable import CFDeckCore

final class TransportTests: XCTestCase {
  func testEphemeralSessionAndResponses() throws {
    let config = try API.configuration("")
    XCTAssertNil(config.urlCache)
    XCTAssertNil(config.httpCookieStorage)
    XCTAssertNil(config.urlCredentialStorage)
    XCTAssertFalse(config.httpShouldSetCookies)
    XCTAssertEqual(config.timeoutIntervalForResource, 90)
    let api = API(accountID: "account", secret: "fixture", allowWrites: false)
    for body in [
      #"{"success":true,"errors":[],"result":[{"success":false}]}"#, #"{"data":{},"errors":null}"#,
    ] {
      let bytes = Data(body.utf8)
      XCTAssertEqual(try api.validate(bytes, status: 200), bytes)
    }
    for body in [
      #"{"success":false}"#, #"{"success":true,"errors":[{"message":"rejected"}]}"#,
      #"{"data":{},"errors":[{"message":"unavailable"}]}"#,
    ] {
      XCTAssertThrowsError(try api.validate(Data(body.utf8), status: 200))
    }
  }

  func testOverviewKeepsOnlyDeploymentSummary() async throws {
    var client = API(accountID: "account", secret: "fixture", allowWrites: false)
    client.testReply = { _ in
      let row: JSON = [
        "name": "storefront",
        "deployment_configs": ["production": ["env_vars": ["REGION": "east"]]],
        "latest_deployment": [
          "id": "release", "latest_stage": ["status": "failure"],
          "environment": "production", "env_vars": ["REGION": "east"],
        ],
      ]
      let result: JSON = ["result": [row]]
      return (try JSONEncoder().encode(result), 200)
    }
    let result = try await client.overviewRows(.pages)
    let page = try XCTUnwrap(result.first)
    XCTAssertEqual(page["name"], "storefront")
    XCTAssertEqual(page["latest_deployment"]["latest_stage"]["status"], "failure")
    XCTAssertEqual(page["latest_deployment"]["id"], "release")
    XCTAssertEqual(page["deployment_configs"], .null)
    XCTAssertEqual(page["latest_deployment"]["env_vars"], .null)
  }
}
