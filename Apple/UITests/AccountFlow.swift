import XCTest

final class AccountFlow: XCTestCase {
  #if targetEnvironment(macCatalyst) || os(macOS)
  @MainActor func testMacAccountClicks() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection",
      "-language", "zh-Hans", "-showCloudTokens", "YES"]
    app.launch()
    let tokens = app.buttons["API 令牌管理"].firstMatch
    XCTAssertTrue(tokens.waitForExistence(timeout: 12))
    tokens.click()
    let configure = app.buttons["configureTokenAccount"]
    XCTAssertTrue(configure.waitForExistence(timeout: 5))
    configure.click()
    let field = app.textFields["accountName"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    let original = try XCTUnwrap(field.value as? String)
    for action in ["cancelAccount", "saveAccount"] {
      field.click()
      field.typeText("draft")
      let changed = try XCTUnwrap(field.value as? String)
      XCTAssertNotEqual(original, changed)
      field.scroll(byDeltaX: 0, deltaY: -500)
      let button = app.buttons[action]
      XCTAssertTrue(button.isHittable)
      button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
      XCTAssertTrue(button.waitForNonExistence(timeout: 4))
      if !configure.waitForExistence(timeout: 2) { tokens.click() }
      configure.click()
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      XCTAssertEqual(field.value as? String, action == "cancelAccount" ? original : changed)
    }
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(field.waitForNonExistence(timeout: 4))
  }
  #endif

  @MainActor func testServiceSearch() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans"]
    app.launch()
    let services = app.buttons["服务"]
    XCTAssertTrue(services.waitForExistence(timeout: 15))
    services.tap()
    let search = app.searchFields.firstMatch
    if !search.isHittable { app.swipeDown() }
    search.tap()
    search.typeText("CORS")
    XCTAssertTrue(app.buttons["R2 存储桶"].firstMatch.waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["Workers"].firstMatch.exists)
  }

  @MainActor func testListShortcut() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans"]
    app.launch()
    XCTAssertTrue(app.buttons["服务"].waitForExistence(timeout: 15))
    app.buttons["服务"].tap()
    app.buttons["Workers"].firstMatch.tap()
    let row = app.buttons["weather"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    let trash = app.buttons["删除 weather"].firstMatch
    XCTAssertTrue(trash.waitForExistence(timeout: 4))
    trash.tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
    XCTAssertFalse(app.alerts.buttons["删除"].isEnabled)
    app.alerts.buttons["取消"].tap()
    XCTAssertTrue(row.exists)
    let shortcut = app.buttons["shortcut-worker-id"].firstMatch
    if !shortcut.exists || !shortcut.isHittable { row.swipeRight() }
    XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
    shortcut.tap()
    XCTAssertTrue(app.buttons["weather-release"].firstMatch.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    XCTAssertTrue(app.buttons["editResource"].firstMatch.waitForExistence(timeout: 6))
  }

  @MainActor func testRenameWorker() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans"]
    app.launch()
    let services = app.buttons["服务"]
    XCTAssertTrue(services.waitForExistence(timeout: 15))
    services.tap()
    let workers = app.buttons["Workers"].firstMatch
    XCTAssertTrue(workers.waitForExistence(timeout: 5))
    workers.tap()
    let item = app.buttons["weather"].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    item.tap()
    let edit = app.buttons["editResource"].firstMatch
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Worker 名称"].exists)
    edit.tap()
    let field = app.textFields["resource.name"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "weather")
    XCTAssertTrue(app.staticTexts["Worker 名称"].firstMatch.exists)
    let save = app.buttons["saveResource"]
    XCTAssertTrue(save.isEnabled)
    save.tap()
    XCTAssertTrue(app.alerts["未能保存"].waitForExistence(timeout: 4))
    app.alerts.buttons["好"].tap()
    field.tap()
    field.typeText("-edge")
    XCTAssertTrue(save.isEnabled)
    save.tap()
    let confirm = app.alerts.buttons["确认保存"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 4))
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Review worker rename"
    screen.lifetime = .keepAlways
    self.add(screen)
    app.alerts.buttons["取消"].tap()
    XCTAssertEqual(field.value as? String, "weather-edge")
    save.tap()
    confirm.tap()
    let renamed = app.buttons["weather-edge"].firstMatch
    XCTAssertTrue(renamed.waitForExistence(timeout: 7))
    renamed.tap()
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    XCTAssertEqual(field.value as? String, "weather-edge")
  }

  @MainActor func testEditForwardingRule() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans",
    ]
    app.launch()
    let services = app.buttons["服务"]
    XCTAssertTrue(services.waitForExistence(timeout: 12))
    services.tap()
    let mail = app.buttons["邮件路由"]
    XCTAssertTrue(mail.waitForExistence(timeout: 5))
    mail.tap()
    let domain = app.buttons.matching(NSPredicate(format: "label CONTAINS 'example.org'")).firstMatch
    XCTAssertTrue(domain.waitForExistence(timeout: 5))
    let mailSummary = app.buttons.matching(NSPredicate(format: "label CONTAINS '规则 1 条' AND label CONTAINS '启用 1'")).firstMatch
    XCTAssertTrue(mailSummary.waitForExistence(timeout: 5))
    domain.tap()
    let edit = app.buttons["editMailRule"].firstMatch
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    let alias = app.textFields["mailAlias"]
    XCTAssertTrue(alias.waitForExistence(timeout: 5))
    XCTAssertTrue(alias.isEnabled)
    XCTAssertEqual(alias.value as? String, "shop@example.org")
    alias.tap()
    alias.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "shop@example.org".count) + "support@example.org")
    let enabled = app.switches["mailEnabled"]
    XCTAssertEqual(enabled.value as? String, "1")
    enabled.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertEqual(enabled.value as? String, "0")
    let save = app.buttons["saveMailRule"]
    XCTAssertTrue(save.isEnabled)
    save.tap()
    let confirm = app.alerts.buttons["确认保存"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 4))
    confirm.tap()
    XCTAssertTrue(app.staticTexts["support@example.org"].waitForExistence(timeout: 6))
    edit.tap()
    XCTAssertTrue(alias.waitForExistence(timeout: 5))
    XCTAssertEqual(alias.value as? String, "support@example.org")
    XCTAssertEqual(enabled.value as? String, "0")
    XCTAssertTrue(app.staticTexts["owner@example.net"].exists || app.buttons.matching(
      NSPredicate(format: "label CONTAINS 'owner@example.net'")).firstMatch.exists)
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Saved forwarding rule with unchanged destination"
    screen.lifetime = .keepAlways
    self.add(screen)
  }

  @MainActor func testDomainDirectory() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-ReadOnlyFixture",
      "-OverviewFixtures", "-language", "zh-Hans"]
    app.launch()
    let services = app.buttons["服务"]
    XCTAssertTrue(services.waitForExistence(timeout: 12))
    services.tap()
    app.buttons["域名与站点"].tap()
    let site = app.buttons.matching(NSPredicate(format: "label CONTAINS 'example.org' AND label CONTAINS 'DNS 2'")).firstMatch
    let external = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Example Registrar'")).firstMatch
    XCTAssertTrue(site.waitForExistence(timeout: 5))
    XCTAssertTrue(external.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '转入中'")).firstMatch.exists)
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Domains and sites"
    screen.lifetime = .keepAlways
    add(screen)
    site.tap()
    XCTAssertTrue(app.buttons["域名注册与续费"].waitForExistence(timeout: 4))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(site.waitForExistence(timeout: 5))
    app.buttons["在本账户注册"].tap()
    XCTAssertTrue(external.waitForNonExistence(timeout: 4))
    app.buttons["findDomain"].tap()
    let input = app.textFields["domainSearchInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    input.tap()
    input.typeText("river")
    app.buttons["domainSearchSubmit"].tap()
    let check = app.buttons["domainCheck-river-notes.dev"]
    XCTAssertTrue(check.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["待核验"].exists)
    check.tap()
    XCTAssertTrue(app.staticTexts["已注册、保留或暂不可注册"].waitForExistence(timeout: 5))
  }

  @MainActor func testReadOnlyBucketRule() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-ReadOnlyFixture",
      "-OverviewFixtures", "-language", "zh-Hans",
    ]
    app.launch()
    let services = app.buttons["服务"]
    XCTAssertTrue(services.waitForExistence(timeout: 12))
    services.tap()
    let buckets = app.buttons["R2 存储桶"]
    for _ in 0..<3 where !buckets.isHittable { app.swipeUp() }
    XCTAssertTrue(buckets.waitForExistence(timeout: 5))
    buckets.tap()
    let bucket = app.buttons["assets"]
    XCTAssertTrue(bucket.waitForExistence(timeout: 5))
    bucket.tap()
    let policies = app.buttons["bucketRules"]
    XCTAssertTrue(policies.waitForExistence(timeout: 5))
    policies.tap()
    let add = app.buttons["addEmptyRule"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(add.isEnabled)
    XCTAssertTrue(add.label.contains("CORS"))
    XCTAssertGreaterThan(add.frame.width, add.frame.height)
    let empty = XCTAttachment(screenshot: app.screenshot())
    empty.name = "Read-only CORS with add action"
    empty.lifetime = .keepAlways
    self.add(empty)
    add.tap()
    let writes = app.switches["allowLocalWrites"]
    XCTAssertTrue(writes.waitForExistence(timeout: 5))
    XCTAssertEqual(writes.value as? String, "0")
    writes.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertEqual(writes.value as? String, "1")
    app.buttons["saveAccess"].tap()
    let name = app.textFields["policyName"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.typeText("test-refactor-cors")
    let origins = app.descendants(matching: .any).matching(identifier: "policyOrigins").firstMatch
    XCTAssertTrue(origins.waitForExistence(timeout: 4))
    origins.tap()
    origins.typeText("https://blog.example.org")
    app.buttons["savePolicy"].tap()
    let confirm = app.alerts.buttons["确认保存"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 4))
    confirm.tap()
    XCTAssertTrue(app.staticTexts["test-refactor-cors"].waitForExistence(timeout: 6))
    app.buttons["生命周期"].tap()
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(add.isEnabled)
    XCTAssertTrue(add.label.contains("生命周期"))
    XCTAssertGreaterThan(add.frame.width, add.frame.height)
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Empty lifecycle rules with add action"
    screen.lifetime = .keepAlways
    self.add(screen)
  }

  @MainActor func testUpdatePreferences() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-OverviewFixtures",
                           "-language", "zh-Hans"]
    app.launch()
    let settings = app.buttons["设置"]
    XCTAssertTrue(settings.waitForExistence(timeout: 12))
    settings.tap()
    let toggle = app.switches["autoUpdates"]
    if !toggle.isHittable { app.swipeUp() }
    XCTAssertTrue(toggle.waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["checkUpdates"].exists)
    let previous = try XCTUnwrap(toggle.value as? String)
    let knob = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
    knob.tap()
    XCTAssertEqual(toggle.value as? String, previous == "1" ? "0" : "1")
    knob.tap()
    XCTAssertEqual(toggle.value as? String, previous)
  }

  @MainActor func testManualSync() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans"]
    app.launch()
    let settings = app.buttons["设置"]
    XCTAssertTrue(settings.waitForExistence(timeout: 12))
    settings.tap()
    let sync = app.buttons["accountSync"]
    XCTAssertTrue(sync.waitForExistence(timeout: 4))
    sync.tap()
    let toggle = app.switches["enableSync"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 4))
    XCTAssertEqual(toggle.value as? String, "0")
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
    app.buttons["generateSyncKey"].tap()
    app.buttons["compareSync"].tap()
    XCTAssertTrue(app.staticTexts["请先选择文件夹"].waitForExistence(timeout: 3))
    app.buttons["WebDAV"].tap()
    app.buttons["compareSync"].tap()
    XCTAssertTrue(app.staticTexts["请填写 HTTPS 文件夹地址、用户名和密码"].waitForExistence(timeout: 3))
    app.buttons["取消"].tap()
    XCTAssertTrue(sync.waitForExistence(timeout: 3))
  }

  @MainActor func testAppProxySettings() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans",
    ]
    app.launch()
    let settings = app.buttons["设置"]
    XCTAssertTrue(settings.waitForExistence(timeout: 12))
    settings.tap()
    let proxy = app.buttons["appProxy"]
    XCTAssertTrue(proxy.waitForExistence(timeout: 4))
    proxy.tap()
    let toggle = app.switches["enableAppProxy"]
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
    app.buttons["SOCKS5"].tap()
    let host = app.textFields["proxyHost"]
    host.tap()
    host.typeText("127.0.0.1")
    let port = app.textFields["proxyPort"]
    port.tap()
    port.typeText("1080")
    app.buttons["saveAppProxy"].tap()
    XCTAssertTrue(proxy.waitForExistence(timeout: 4))
    proxy.tap()
    XCTAssertTrue(app.buttons["SOCKS5"].isSelected)
    XCTAssertEqual(port.value as? String, "1080")
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
    app.buttons["saveAppProxy"].tap()
    XCTAssertTrue(proxy.waitForExistence(timeout: 4))
  }

  @MainActor func testOptionalTokenManagement() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "zh-Hans",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 12))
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
    let configure = app.buttons["configureTokenAccount"]
    XCTAssertTrue(configure.waitForExistence(timeout: 5))
    configure.tap()
    let field = app.textFields["accountName"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    let original = field.value as? String
    field.tap()
    field.typeText("draft")
    app.buttons["cancelAccount"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    configure.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, original)
    app.buttons["saveAccount"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    if !configure.exists { app.buttons["cloudTokens"].tap() }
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
    XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 12))
    let empty = app.staticTexts["今日暂无 Workers AI 用量记录"]
    let ai = app.buttons.matching(NSPredicate(format: "label CONTAINS '今日暂无 Workers AI 用量记录'"))
      .firstMatch
    XCTAssertTrue(ai.waitForExistence(timeout: 5))
    if !ai.isHittable { app.swipeUp() }
    ai.tap()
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
    XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10))
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Overview"
    screen.lifetime = .keepAlways
    add(screen)
    app.terminate()
    app.launchArguments = ["-UITesting", "-language", "en"]
    app.launch()
    XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.secureTextFields["apiToken"].exists)
  }

  @MainActor func testOverviewAndPublicLookup() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection",
      "-OverviewFixtures", "-language", "zh-Hans",
    ]
    app.launch()
    let metric = app.buttons["trafficMetric1"]
    XCTAssertTrue(metric.waitForExistence(timeout: 12))
    let menu = app.buttons["trafficSite"]
    XCTAssertEqual(menu.label, "全部域名")
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Overview"
    shot.lifetime = .keepAlways
    add(shot)
    metric.tap()
    XCTAssertTrue(metric.isSelected)
    menu.tap()
    XCTAssertTrue(app.buttons["全部域名"].waitForExistence(timeout: 4))
    app.buttons["example.net"].tap()
    XCTAssertTrue(app.staticTexts["这段时间没有 HTTP 流量记录"].waitForExistence(timeout: 5))
    XCTAssertEqual(menu.label, "example.net")
    menu.tap()
    app.buttons["全部域名"].tap()
    XCTAssertTrue(metric.waitForExistence(timeout: 4))
    XCTAssertEqual(menu.label, "全部域名")
    XCTAssertTrue(metric.isSelected)
    app.swipeUp()
    let check = app.buttons["lookup-site"]
    XCTAssertTrue(check.waitForExistence(timeout: 5))
    check.tap()
    app.buttons["runLookup"].tap()
    XCTAssertTrue(app.staticTexts["192.0.2.16"].waitForExistence(timeout: 5))
  }

  @MainActor func testDNSProxyFilter() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "en",
    ]
    app.launch()
    let tab = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'")).firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 12))
    tab.tap()
    let blog = app.staticTexts["blog.example.org"]
    let cdn = app.staticTexts["cdn.example.org"]
    XCTAssertTrue(blog.waitForExistence(timeout: 5))
    XCTAssertTrue(cdn.exists)
    let domains = app.buttons["dnsDomainFilter"]
    XCTAssertTrue(domains.label.contains("All domains"))
    domains.tap()
    let domain = app.buttons["example.org"]
    XCTAssertTrue(domain.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["All domains"].exists)
    domain.tap()
    XCTAssertTrue(domains.label.contains("example.org"))
    XCTAssertTrue(blog.waitForExistence(timeout: 5))
    domains.tap()
    app.buttons["All domains"].tap()
    XCTAssertTrue(domains.label.contains("All domains"))
    XCTAssertTrue(cdn.waitForExistence(timeout: 5))
    let types = app.buttons["dnsTypeFilter"]
    types.tap()
    let absentType = app.buttons["AAAA"]
    XCTAssertTrue(absentType.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["All types"].exists)
    absentType.tap()
    XCTAssertTrue(app.staticTexts["No matching records"].waitForExistence(timeout: 5))
    XCTAssertFalse(blog.exists)
    XCTAssertFalse(cdn.exists)
    types.tap()
    app.buttons["A"].tap()
    XCTAssertTrue(blog.waitForExistence(timeout: 5))
    XCTAssertTrue(cdn.exists)
    types.tap()
    app.buttons["All types"].tap()
    XCTAssertTrue(types.label.contains("All types"))
    XCTAssertTrue(blog.waitForExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "DNS"
    shot.lifetime = .keepAlways
    add(shot)
    let filter = app.buttons["dnsProxyFilter"]
    filter.tap()
    app.buttons["Proxied"].tap()
    XCTAssertTrue(blog.waitForNonExistence(timeout: 4))
    XCTAssertTrue(cdn.exists)
    filter.tap()
    app.buttons["DNS only"].tap()
    XCTAssertTrue(cdn.waitForNonExistence(timeout: 4))
    XCTAssertTrue(blog.exists)
    filter.tap()
    app.buttons["All"].tap()
    XCTAssertTrue(cdn.waitForExistence(timeout: 4))
    XCTAssertTrue(blog.exists)
  }

  @MainActor func testSearchAndEditRecord() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-UITesting", "-EmptyWorkspace", "-SeedTestConnection", "-language", "en",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["accountMenu"].waitForExistence(timeout: 12))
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
