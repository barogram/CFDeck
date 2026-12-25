import XCTest

final class AccountFlow: XCTestCase {
  @MainActor func testOptionalTokenManagement() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 12))
    app.buttons["设置"].tap()
    let toggle = app.switches["showCloudTokens"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    if toggle.value as? String == "1" {
      toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
    XCTAssertFalse(app.buttons["cloudTokens"].exists)
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertTrue(app.buttons["cloudTokens"].waitForExistence(timeout: 4))
    app.buttons["cloudTokens"].tap()
    let create = app.buttons["createCloudToken"]
    XCTAssertTrue(create.waitForExistence(timeout: 5))
    create.tap()
    let name = app.textFields["cloudTokenName"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.typeText("test-refactor-preview")
    app.buttons["addPolicy"].tap()
    app.buttons["policyPermissions"].tap()
    app.buttons["Pages Read"].tap()
    app.buttons["授权策略"].tap()
    app.buttons["完成"].tap()
    app.buttons["下一步"].tap()
    XCTAssertTrue(app.buttons["submitCloudToken"].waitForExistence(timeout: 5))
  }

  @MainActor func testEmptyUsageAndModelCatalog() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-EmptyAIUsage", "-language",
      "zh-Hans",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 12))
    app.swipeUp()
    let empty = app.staticTexts["今日暂无 Workers AI 用量记录"]
    XCTAssertTrue(empty.waitForExistence(timeout: 5))
    app.buttons["Workers AI"].tap()
    XCTAssertTrue(app.buttons["选择 WAV 文件…"].waitForExistence(timeout: 5))
    XCTAssertTrue(empty.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["重试"].exists)
    app.swipeUp()
    XCTAssertTrue(app.staticTexts["@cf/baai/bge-base-en-v1.5"].waitForExistence(timeout: 5))
  }

  @MainActor func testConnectRestoreAndSearch() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-language", "zh-Hans"]
    app.launch()
    let id = app.textFields["accountID"]
    XCTAssertTrue(id.waitForExistence(timeout: 12))
    id.tap()
    id.typeText(String(repeating: "a", count: 32))
    let token = app.secureTextFields["apiToken"]
    token.tap()
    token.typeText("local-fixture")
    app.switches.firstMatch.tap()
    app.buttons["connect"].tap()
    XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 10))
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Overview"
    screen.lifetime = .keepAlways
    add(screen)
    app.terminate()
    app.launchArguments = ["-UITesting", "-language", "en"]
    app.launch()
    XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.secureTextFields["apiToken"].exists)
  }

  @MainActor func testSearchAndEditRecord() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "en",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 12))
    let searchTab = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'"))
      .firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout: 4))
    searchTab.tap()
    let search = app.textFields["dnsSearch"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("blo\n")
    let result = app.staticTexts["blog.example.org"]
    XCTAssertTrue(result.waitForExistence(timeout: 6))
    result.tap()
    let save = app.buttons["saveDNS"]
    XCTAssertTrue(save.waitForExistence(timeout: 6))
    XCTAssertTrue(save.isEnabled)
    let toggle = app.switches.firstMatch
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertEqual(toggle.value as? String, "1")
    save.tap()
    XCTAssertTrue(
      app.descendants(matching: .any).matching(identifier: "recordProxied").firstMatch
        .waitForExistence(timeout: 6))
  }
}
