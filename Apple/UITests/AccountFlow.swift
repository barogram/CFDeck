import XCTest

final class AccountFlow: XCTestCase {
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
