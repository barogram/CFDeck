import Foundation

enum AccessReadback {
  // 响应会补齐默认值和策略 ID，只核对本次请求中明确提交的配置。
  static func contains(_ current: JSON, expected: JSON) -> Bool {
    switch expected {
    case .object(let values):
      guard case .object = current else { return false }
      return values.allSatisfy { contains(current[$0.key], expected: $0.value) }
    case .array(let values):
      guard case .array(let actual) = current, actual.count == values.count else { return false }
      return zip(actual, values).allSatisfy { contains($0.0, expected: $0.1) }
    default: return current == expected
    }
  }
}
