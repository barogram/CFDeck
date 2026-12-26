import SwiftUI

struct ResourcePresentation {
  let kind: Resource
  let row: JSON
  let locale: Locale

  private func t(_ zh: String, _ en: String) -> String { locale.t(zh, en) }

  private var deployment: JSON { kind == .pages ? row["latest_deployment"] : row }
  var state: (String, Color)? {
    switch kind {
    case .logs:
      if let status = Int(row["status_code"].string) {
        return ("HTTP \(status)", status >= 400 ? .red : status < 300 ? .green : .secondary)
      }
      if case .bool(let ok) = row["success"] {
        return ok ? (t("成功", "Success"), .green) : (t("失败", "Failed"), .red)
      }
    case .workers:
      if case .bool(let enabled) = row["observability"]["enabled"] {
        return enabled
          ? (t("观测已开启", "Observability on"), .blue) : (t("观测已关闭", "Observability off"), .secondary)
      }
    case .gateways:
      if case .bool(let enabled) = row["collect_logs"] {
        return enabled ? (t("记录日志", "Logging on"), .blue) : (t("日志已关闭", "Logging off"), .secondary)
      }
    case .pages, .pageBuilds:
      if kind == .pages, row.fields.keys.contains("latest_deployment"), deployment == .null {
        return (t("未部署", "No deployment"), .secondary)
      }
    default: break
    }
    let raw = deployment["latest_stage"].first("status")
    let status = raw.isEmpty ? row["status"].string : raw
    switch status {
    case "success": return (t("成功", "Succeeded"), .green)
    case "active" where !raw.isEmpty: return (t("部署中", "Deploying"), .blue)
    case "active": return (t("已生效", "Active"), .green)
    case "idle": return (t("等待中", "Waiting"), .secondary)
    case "failure", "failed", "error": return (t("失败", "Failed"), .red)
    case "pending", "queued": return (t("等待中", "Pending"), .orange)
    case "active_deployment", "running": return (t("进行中", "Running"), .blue)
    case "canceled", "cancelled": return (t("已取消", "Canceled"), .secondary)
    case "inactive", "disabled": return (t("已停用", "Disabled"), .secondary)
    case "":
      if case .bool(let enabled) = row["enabled"] {
        return enabled ? (t("已启用", "Enabled"), .green) : (t("已停用", "Disabled"), .secondary)
      }
      return nil
    default: return (status, .secondary)
    }
  }

  var description: String {
    var parts = [String]()
    switch kind {
    case .pages:
      parts = [row["production_branch"].string, row["subdomain"].string]
    case .pageBuilds:
      let env = row["environment"].string
      parts = [
        env == "production" ? t("生产", "Production") : env == "preview" ? t("预览", "Preview") : env,
        row["deployment_trigger"]["metadata"]["branch"].string,
      ]
    case .buckets: break
    case .logs:
      parts = [row.first("provider", "provider_id")].filter { $0 != kind.title(row) }
      if row["cached"] == .bool(true) { parts.append(t("缓存命中", "Cache hit")) }
    case .gateways:
      if !row["cache_ttl"].string.isEmpty { parts.append("TTL " + row["cache_ttl"].string + " s") }
      if row["authentication"] == .bool(true) { parts.append(t("需要鉴权", "Auth required")) }
    case .workers, .scripts:
      parts = [row["tags"].items.map(\.string).joined(separator: " · ")]
    case .versions, .routeVersions:
      parts = [row["annotations"]["workers/message"].string, row["metadata"]["source"].string]
    case .deployments:
      parts = [
        row["strategy"].string,
        row["versions"].items.map { $0["percentage"].string + "%" }.joined(separator: " / "),
      ]
    case .secrets: parts = [row["type"].string]
    default: parts = [row.first("service", "script", "type"), row["cname_target"].string]
    }
    let stamp = row.first(
      "modified_on", "modified_at", "updated_at", "deployed_on", "created_at", "created_on",
      "creation_date")
    if !stamp.isEmpty { parts.append(listDate(stamp, locale: locale)) }
    return parts.filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

struct ResourceListLabel: View {
  let kind: Resource
  let row: JSON
  var usage: WorkerActivity.Usage?
  var bucket: Endpoint?
  var refreshID = 0
  @State private var details: JSON?
  @State private var missing = false
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var size

  private func metric(_ label: String, _ value: String, warning: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).foregroundStyle(.secondary)
      Text(value).fontWeight(.medium).foregroundStyle(warning ? Color.red : .primary)
    }.font(.caption.monospacedDigit()).frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var parameters: some View {
    if kind == .gateways {
      let ttl = row["cache_ttl"].string
      let seconds = Int(ttl) ?? 0
      let duration = seconds >= 86400 && seconds % 86400 == 0
        ? String(seconds / 86400) + l.t(" 天", " d") : ttl + " s"
      metric(l.t("缓存 TTL", "Cache TTL"), ttl.isEmpty ? "—" : duration)
      let auth = row["authentication"]
      metric(l.t("请求鉴权", "Authentication"), auth == .bool(true) ? l.t("开启", "On")
        : auth == .bool(false) ? l.t("关闭", "Off") : "—")
    } else if kind == .workers {
      metric(l.t("调用 · 24h", "Requests · 24h"), usage?.requests.formatted() ?? "—")
      metric(l.t("错误 · 24h", "Errors · 24h"), usage?.errors.formatted() ?? "—",
        warning: (usage?.errors ?? 0) > 0)
    } else if kind == .buckets {
      let data = details ?? row
      let raw = data["storage_class"].string
      let storage = raw == "Standard" ? l.t("标准", "Standard")
        : raw == "InfrequentAccess" ? l.t("低频访问", "Infrequent Access") : raw
      let location = data["location"].string.uppercased()
      let fallback = missing || details != nil ? "—" : "…"
      metric(l.t("默认存储类型", "Default class"), storage.isEmpty ? fallback : storage)
      metric(l.t("位置", "Location"), location.isEmpty ? fallback : location)
    }
  }

  var body: some View {
    let info = ResourcePresentation(kind: kind, row: row, locale: l)
    let summary = kind == .gateways ? listDate(row["created_at"].string, locale: l) : info.description
    let compact = width != .regular || size.isAccessibilitySize
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      VStack(alignment: .leading, spacing: 4) {
        Text(kind.title(row)).font(.headline).lineLimit(2).truncationMode(.middle)
        if !summary.isEmpty {
          Text(summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(2)
        }
        if compact && (kind == .workers || kind == .buckets || kind == .gateways) { HStack { parameters } }
      }.frame(maxWidth: .infinity, alignment: .leading)
      if !compact && (kind == .workers || kind == .buckets || kind == .gateways) {
        HStack { parameters }.frame(width: 240)
      }
      if let status = info.state {
        ListStatus(text: status.0, color: status.1)
          .frame(width: !compact && kind == .workers ? 110 : nil, alignment: .leading)
      }
    }.padding(.vertical, 4).contentShape(.rect)
    .task(id: refreshID) {
      guard let bucket, row["storage_class"] == .null || row["location"] == .null else { return }
      do {
        let value = try await bucket.api.json("GET", bucket.itemPath(row))
        guard !Task.isCancelled else { return }
        guard value["name"] == row["name"] else { throw DeckError.conflict }
        details = value
        missing = false
      } catch {
        guard !Task.isCancelled else { return }
        details = nil
        missing = true
      }
    }
  }
}

extension Resource {
  func listMetrics(_ rows: [JSON], more: Bool, total: Int?, locale: Locale) -> [(String, String)] {
    var values = [
      (more ? locale.t("已载入", "Loaded") : locale.t(label.0, label.1), rows.count.formatted())
    ]
    if more, let total, total > rows.count {
      values.append((locale.t("总数", "Total"), total.formatted()))
    }
    func add(_ zh: String, _ en: String, _ include: (JSON) -> Bool?) {
      let known = rows.compactMap(include)
      guard !known.isEmpty else { return }
      let count = known.filter { $0 }.count
      values.append((locale.t(zh, en), known.count == rows.count ? count.formatted() : "—"))
    }
    func flag(_ value: JSON) -> Bool? {
      if case .bool(let value) = value { return value }
      return nil
    }
    switch self {
    case .pages, .pageBuilds:
      let builds = self == .pages ? rows.map { $0["latest_deployment"] } : rows
      if builds.allSatisfy({
        $0["latest_stage"]["status"] != .null || (self == .pages && $0 == .null)
      }),
        self != .pages || rows.allSatisfy({ $0.fields.keys.contains("latest_deployment") })
      {
        let statuses = builds.map { $0["latest_stage"]["status"].string }
        values.append(
          (locale.t("部署成功", "Succeeded"), statuses.filter { $0 == "success" }.count.formatted()))
        values.append(
          (
            locale.t("部署失败", "Failed"),
            statuses.filter { ["failure", "failed", "error"].contains($0) }.count.formatted()
          ))
      }
    case .workers:
      add("观测已开启", "Observability on") { flag($0["observability"]["enabled"]) }
    case .logs:
      add("HTTP 错误", "HTTP errors") { Int($0["status_code"].string).map { $0 >= 400 } }
      add("缓存命中", "Cache hits") { flag($0["cached"]) }
    case .gateways:
      add("记录日志", "Logging on") { flag($0["collect_logs"]) }
    default:
      add("已启用", "Enabled") { flag($0["enabled"]) }
    }
    return values
  }
}
