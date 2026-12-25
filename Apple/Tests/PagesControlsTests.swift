import XCTest

@testable import CFDeckCore

private actor PagesFixture {
  var project: JSON = [
    "id": "project", "name": "notes", "production_branch": "main",
    "source": ["type": "github", "config": ["repo_name": "notes"]],
    "build_config": [
      "build_command": "npm run build", "destination_dir": "dist", "root_dir": "/",
      "build_caching": .bool(true),
    ],
    "deployment_configs": [
      "production": [
        "env_vars": [
          "KEEP": ["type": "plain_text", "value": "retained"], "PASSWORD": ["type": "secret_text"],
        ], "compatibility_date": "2026-01-01", "compatibility_flags": [],
      ],
      "preview": ["env_vars": [:]],
    ],
  ]
  var writes = [JSON]()
  var deploymentBody = ""
  var deploymentContentType = ""
  func reply(_ request: URLRequest) throws -> (Data, Int) {
    let path = request.url!.path
    if request.httpMethod == "GET" && path.hasSuffix("/history/logs") {
      return try envelope(["data": [["line": "Build complete", "ts": "2026-01-01T00:00:00Z"]]])
    }
    if request.httpMethod == "GET" && path.hasSuffix("/deployments/deployment-id") {
      return try envelope(["id": "deployment-id", "environment": "preview"])
    }
    if request.httpMethod == "POST" && path.hasSuffix("/deployments") {
      deploymentBody = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
      deploymentContentType = request.value(forHTTPHeaderField: "Content-Type") ?? ""
      return try envelope(["id": "deployment-id"])
    }
    if request.httpMethod == "PATCH" {
      let body = try JSON(data: XCTUnwrap(request.httpBody))
      writes.append(body)
      merge(body, into: &project)
    }
    return try envelope(project)
  }
  func state() -> JSON { project }
  func allWrites() -> [JSON] { writes }
  func change() {
    project["deployment_configs"]["production"]["env_vars"]["CONCURRENT"] = [
      "type": "plain_text", "value": "other",
    ]
  }
  func multipart() -> (String, String) { (deploymentBody, deploymentContentType) }
  private func envelope(_ result: JSON) throws -> (Data, Int) {
    (try JSONEncoder().encode(["success": .bool(true), "result": result] as JSON), 200)
  }
  private func merge(_ patch: JSON, into target: inout JSON) {
    for (key, value) in patch.fields {
      if value == .null {
        var fields = target.fields
        fields.removeValue(forKey: key)
        target = .object(fields)
      } else if case .object = value {
        var child = target[key]
        merge(value, into: &child)
        target[key] = child
      } else {
        target[key] = value
      }
    }
  }
}

final class PagesControlsTests: XCTestCase {
  func testEmptyVariablesStillRequireAValidEnvironment() throws {
    let project: JSON = ["deployment_configs": ["production": [:], "preview": ["env_vars": .null]]]
    XCTAssertEqual(try PagesControls.variables(project, environment: .production), [:])
    XCTAssertEqual(try PagesControls.variables(project, environment: .preview), [:])
    XCTAssertThrowsError(try PagesControls.variables([:], environment: .preview))
  }

  private func client(_ server: PagesFixture, writes: Bool = true) -> PagesControls {
    var api = API(
      accountID: String(repeating: "a", count: 32), secret: "fixture", allowWrites: writes)
    api.testReply = { try await server.reply($0) }
    return PagesControls(api: api, project: api.root + "/pages/projects/notes/deployments")
  }

  func testVariableCreateReplaceDeletePreservesOtherKeysAndSecrets() async throws {
    let server = PagesFixture()
    let control = client(server)
    var state = try await control.read()
    state = try await control.saveVariable(
      environment: .production, name: "SITE_URL", value: "https://notes.example", secret: false,
      expected: state, creating: true)
    state = try await control.saveVariable(
      environment: .production, name: "SITE_URL", value: "https://www.example", secret: false,
      expected: state)
    state = try await control.saveVariable(
      environment: .production, name: "SITE_URL", value: nil, secret: false, expected: state)
    let variables = try PagesControls.variables(state, environment: .production)
    XCTAssertEqual(variables["KEEP"]?["value"], "retained")
    XCTAssertEqual(variables["PASSWORD"]?["type"], "secret_text")
    XCTAssertNil(variables["SITE_URL"])
    let writes = await server.allWrites()
    XCTAssertEqual(writes.count, 3)
    XCTAssertEqual(writes.last?["deployment_configs"]["production"]["env_vars"]["SITE_URL"], .null)
    XCTAssertTrue(
      writes.allSatisfy { $0["deployment_configs"]["production"]["env_vars"].fields.count == 1 })
  }

  func testSecretReplacementNeverResendsOtherSecrets() async throws {
    let server = PagesFixture()
    let control = client(server)
    let state = try await control.read()
    let updated = try await control.saveVariable(
      environment: .production, name: "PASSWORD", value: "new-secret", secret: true, expected: state
    )
    XCTAssertEqual(
      updated["deployment_configs"]["production"]["env_vars"]["PASSWORD"]["type"], "secret_text")
    let writes = await server.allWrites()
    XCTAssertEqual(writes.first?["deployment_configs"]["production"]["env_vars"].fields.count, 1)
  }

  func testConcurrentVariableChangeRejectsBeforeWrite() async throws {
    let server = PagesFixture()
    let control = client(server)
    let state = try await control.read()
    await server.change()
    do {
      _ = try await control.saveVariable(
        environment: .production, name: "PASSWORD", value: nil, secret: true, expected: state)
      XCTFail("Expected conflict")
    } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.conflict.zh) }
    let writes = await server.allWrites()
    XCTAssertTrue(writes.isEmpty)
  }

  func testBuildAndFunctionsSettingsAreScopedAndReadBack() async throws {
    let server = PagesFixture()
    let control = client(server)
    var state = try await control.read()
    state = try await control.saveBuild(
      expected: state, branch: "release", command: "npm run generate", output: "public",
      root: "/site", caching: false)
    XCTAssertEqual(state["production_branch"], "release")
    state = try await control.saveFunctions(
      environment: .production, date: "2026-02-01", flags: ["nodejs_compat"], expected: state)
    XCTAssertEqual(state["deployment_configs"]["production"]["compatibility_date"], "2026-02-01")
    XCTAssertNotNil(try PagesControls.variables(state, environment: .production)["PASSWORD"])
  }

  func testGitDeploymentUsesMultipartAndReadbackAndLogs() async throws {
    let server = PagesFixture()
    let control = client(server)
    let state = try await control.read()
    let deployment = try await control.deploy(branch: "feature/docs", expected: state)
    XCTAssertEqual(deployment["id"], "deployment-id")
    let (body, contentType) = await server.multipart()
    XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))
    XCTAssertTrue(body.contains("name=\"branch\"\r\n\r\nfeature/docs\r\n"))
    let logs = try await control.logs(deployment: "deployment-id")
    XCTAssertEqual(logs["data"].items.first?["line"], "Build complete")
  }

  func testReadOnlyAndInvalidInputsCannotWrite() async throws {
    let server = PagesFixture()
    let control = client(server, writes: false)
    let state = await server.state()
    do {
      _ = try await control.saveVariable(
        environment: .production, name: "NEW", value: "value", secret: false, expected: state,
        creating: true)
      XCTFail("Expected read-only guard")
    } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.denied.zh) }
    do {
      try await control.purgeCache()
      XCTFail("Expected read-only guard")
    } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.denied.zh) }
    do {
      _ = try await client(server).deploy(branch: "invalid\r\nbranch", expected: state)
      XCTFail("Expected invalid branch")
    } catch is DeckError {}
    let writes = await server.allWrites()
    XCTAssertTrue(writes.isEmpty)
  }
}
