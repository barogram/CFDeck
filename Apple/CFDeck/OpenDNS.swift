import AppIntents
import SwiftUI

@MainActor @Observable final class NavigationState {
  static let shared = NavigationState()
  var tab = 0
}

struct OpenDNS: AppIntent {
  static var title: LocalizedStringResource = "打开 DNS 搜索"
  static var supportedModes: IntentModes { .foreground }
  @MainActor func perform() async throws -> some IntentResult {
    NavigationState.shared.tab = 2
    return .result()
  }
}
