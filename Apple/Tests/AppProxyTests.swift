import Network
import XCTest

@testable import CFDeckCore

final class AppProxyTests: XCTestCase {
  func testOverridesAndRestoresIndividualProxies() throws {
    let first = Account(
      label: "Home", tokens: [Token(secret: "fixture")],
      connections: [.resend: Connection(secret: "fixture")], proxy: "http://local.test:8899")
    let second = Account(label: "Studio", tokens: [Token(secret: "fixture")])
    let previous = Workspace(accounts: [first, second])
    var store = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(previous))
    XCTAssertNil(store.appProxy)
    store.appProxy = AppProxy(enabled: true, kind: .socks5, host: "::1", port: "1080")
    store = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(store))
    XCTAssertEqual(store.active?.api(.domains)?.proxy, "socks5://[::1]:1080")
    XCTAssertEqual(store.active?.integration(.resend)?.proxy, "socks5://[::1]:1080")
    XCTAssertEqual(store.accounts.first?.proxy, "http://local.test:8899")
    store.selected = second.id
    XCTAssertEqual(store.active?.api(.workers)?.proxy, "socks5://[::1]:1080")
    store.appProxy?.enabled = false
    XCTAssertEqual(store.active?.effectiveProxy, "")
    store.selected = first.id
    XCTAssertEqual(store.active?.effectiveProxy, first.proxy)
  }

  func testBothProtocolsRejectInvalidSettingsAndFailover() throws {
    for kind in AppProxy.Kind.allCases {
      var proxy = AppProxy(enabled: true, kind: kind, host: "127.0.0.1", port: "8080")
      try proxy.validate()
      let routes = try API.configuration(proxy.address).proxyConfigurations
      XCTAssertEqual(routes.count, 1)
      XCTAssertEqual(routes.first?.allowFailover, false)
      proxy.host = "::1"
      try proxy.validate()
      for invalid in ["", "https://proxy", "example.org:80", "user@host", "a/b"] {
        proxy.host = invalid
        XCTAssertThrowsError(try proxy.validate())
      }
      proxy.host = "proxy.test"
      for invalid in ["0", "65536", "-5", "80/path", ""] {
        proxy.port = invalid
        XCTAssertThrowsError(try proxy.validate())
      }
    }
  }
}
