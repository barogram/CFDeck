import Foundation

enum TunnelRevision {
  // 路由列表包含隧道和虚拟网络名称，详情接口不返回这些展示字段。
  static func matches(_ current: JSON, _ original: JSON, network: Bool) -> Bool {
    let keys =
      network
      ? ["id", "name", "comment", "is_default_network", "created_at", "deleted_at"]
      : ["id", "network", "tunnel_id", "comment", "virtual_network_id", "created_at", "deleted_at"]
    guard !original["id"].string.isEmpty, current["id"] == original["id"] else { return false }
    return keys.allSatisfy { current[$0] == original[$0] }
  }
}
