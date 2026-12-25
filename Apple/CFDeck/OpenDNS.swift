import AppIntents
import SwiftUI

enum AppRoute: Hashable {
  case overview, services, settings, tool(Tool)
}

@MainActor @Observable final class NavigationState {
  static let shared = NavigationState()
  var tab: AppRoute = .overview
}

struct OpenDNS: AppIntent {
  static var title: LocalizedStringResource = "打开 DNS 搜索"
  static var supportedModes: IntentModes { .foreground }
  @MainActor func perform() async throws -> some IntentResult {
    NavigationState.shared.tab = .tool(.dns)
    return .result()
  }
}
