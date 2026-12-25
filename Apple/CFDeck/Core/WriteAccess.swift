import Foundation
import Observation
import os

enum WriteTarget: Hashable, Sendable {
  case token(UUID)
  case connection(Integration)
}

// 页面保留的 API 副本与网络任务共用同一个开关。切换凭证时旧引用失效。
@Observable final class WriteAccess: @unchecked Sendable, Equatable {
  let owner: UUID
  let target: WriteTarget
  @ObservationIgnored private let state: OSAllocatedUnfairLock<Bool>

  init(owner: UUID, target: WriteTarget, enabled: Bool) {
    self.owner = owner
    self.target = target
    state = OSAllocatedUnfairLock(initialState: enabled)
  }

  var enabled: Bool {
    access(keyPath: \.enabled)
    return state.withLock { $0 }
  }

  func set(_ newValue: Bool) {
    guard enabled != newValue else { return }
    withMutation(keyPath: \.enabled) { state.withLock { $0 = newValue } }
  }

  static func == (lhs: WriteAccess, rhs: WriteAccess) -> Bool { lhs === rhs }
}

protocol WriteSource {
  var allowWrites: Bool { get }
  var permission: WriteAccess? { get }
}

extension API: WriteSource {}
extension ObjectCredentials: WriteSource {}

extension Account {
  var writeFlags: [WriteTarget: Bool] {
    var flags: [WriteTarget: Bool] = [:]
    for key in tokens { flags[.token(key.id)] = key.writes }
    for (kind, value) in connections { flags[.connection(kind)] = value.writes }
    return flags
  }

  var withoutWriteFlags: Account {
    var copy = self
    copy.writeAccess = [:]
    for i in tokens.indices { copy.tokens[i].writes = false }
    for kind in connections.keys { copy.connections[kind]?.writes = false }
    return copy
  }

  mutating func setWrites(_ enabled: Bool, for target: WriteTarget) throws {
    switch target {
    case .token(let id):
      guard let i = tokens.firstIndex(where: { $0.id == id }) else { throw DeckError.conflict }
      tokens[i].writes = enabled
    case .connection(let kind):
      guard connections[kind] != nil else { throw DeckError.conflict }
      connections[kind]?.writes = enabled
    }
  }
}
