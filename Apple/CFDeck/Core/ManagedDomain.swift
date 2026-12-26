import Foundation

struct ManagedDomain {
  let api: API
  let bucket: String
  private var path: String { api.root + "/r2/buckets/" + bucket.segment + "/domains/managed" }

  func read() async throws -> JSON {
    let result = try await api.json("GET", path)
    guard case .bool = result["enabled"], !result["domain"].string.isEmpty else {
      throw DeckError.unexpected
    }
    return result
  }

  func toggle(_ expected: JSON) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    guard case .bool(let old) = expected["enabled"] else { throw DeckError.unexpected }
    guard try await read() == expected else { throw DeckError.conflict }
    _ = try await api.json("PUT", path, body: ["enabled": .bool(!old)])
    let updated = try await read()
    guard updated["enabled"] == .bool(!old), updated["domain"] == expected["domain"] else {
      throw DeckError("已提交，请刷新核对公开访问状态。", "Submitted. Refresh to check public access.")
    }
    return updated
  }
}
