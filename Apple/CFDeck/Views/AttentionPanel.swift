import SwiftUI

extension DomainRenewal {
  func countdown(_ l: Locale) -> String {
    switch days {
    case ..<0: return l.t("已过期", "Expired")
    case 0: return l.t("今天到期", "Due today")
    case 1: return l.t("明天到期", "Due tomorrow")
    default: return l.t("\(days) 天后", "In \(days) days")
    }
  }
}

extension JSON {
  func siteStatus(_ l: Locale) -> String {
    if self["paused"] == .bool(true) { return l.t("已暂停", "Paused") }
    switch self["status"].string {
    case "active": return l.t("已生效", "Active")
    case "pending": return l.t("待激活", "Pending")
    case "moved": return l.t("已迁出", "Moved")
    case "initializing": return l.t("初始化中", "Initializing")
    case "": return l.t("未知", "Unknown")
    default: return self["status"].string
    }
  }
}

struct AttentionPanel: View {
  let account: Account
  let items: [Tool: SummaryItem]
  let renewals: [DomainRenewal]
  let reload: () -> Void
  @Environment(\.locale) private var l
  let wide: Bool
  @State private var expanded = false

  private struct Notice: Identifiable {
    let tool: Tool
    let name: String
    let detail: String
    let row: JSON
    let urgent: Bool
    var id: String { tool.icon + name + row["id"].string }
  }

  private var notices: [Notice] {
    var list = renewals.filter { $0.days <= 30 }.map { renewal in
      Notice(
        tool: .resource(.registrar), name: renewal.id,
        detail: l.t("域名到期", "Domain expiry") + " · " + renewal.countdown(l),
        row: renewal.row, urgent: renewal.days <= 7)
    }
    for row in items[.tunnel]?.rows ?? [] {
      let status = row["status"].string
      guard status == "down" || status == "degraded" else { continue }
      list.append(
        Notice(
          tool: .tunnel, name: row["name"].string,
          detail: status == "down" ? l.t("隧道离线", "Tunnel down") : l.t("隧道连接不稳定", "Tunnel degraded"),
          row: row, urgent: status == "down"))
    }
    for row in items[.resource(.pages)]?.rows ?? [] {
      let deployment = row["latest_deployment"]
      guard deployment["latest_stage"]["status"].string == "failure" else { continue }
      let detail: String
      switch deployment["environment"].string {
      case "production": detail = l.t("Pages 生产部署失败", "Pages production deployment failed")
      case "preview": detail = l.t("Pages 预览部署失败", "Pages preview deployment failed")
      default: detail = l.t("Pages 最近部署失败", "Latest Pages deployment failed")
      }
      list.append(
        Notice(
          tool: .resource(.pages), name: row["name"].string,
          detail: detail, row: row, urgent: deployment["environment"].string == "production"))
    }
    if let workers = items[.resource(.workers)], let activity = workers.activity {
      for script in activity.failures {
        list.append(
          Notice(
            tool: workers.tool, name: script.name,
            detail: l.t(
              "Workers · 24 小时内 \(script.errors) 次错误", "Workers · \(script.errors) errors in 24h"),
            row: workers.rows.first { $0["name"].string == script.name } ?? .null, urgent: false))
      }
    }
    for row in items[.resource(.zones)]?.rows ?? [] where !row.siteIsActive {
      list.append(
        Notice(
          tool: .resource(.zones), name: row["name"].string,
          detail: l.t("域名", "Domain") + " · " + row.siteStatus(l), row: row, urgent: false))
    }
    return list.sorted { $0.urgent && !$1.urgent }
  }

  var body: some View {
    let all = notices
    if all.count == 1, let notice = all.first {
      NavigationLink {
        destination(notice)
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "bell.badge.fill").foregroundStyle(notice.urgent ? Color.red : .orange)
          Text(notice.name).font(.subheadline.bold()).lineLimit(1).truncationMode(.middle)
          Text(notice.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
          Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 15).frame(minHeight: 44)
        .background(
          (notice.urgent ? Color.red : .orange).opacity(0.10), in: .rect(cornerRadius: 18)
        )
        .contentShape(.rect)
      }.buttonStyle(.plain)
    } else if !all.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Label(l.t("需要关注", "Needs attention"), systemImage: "bell.badge.fill")
            .font(.headline).foregroundStyle(.primary, .orange)
          Text(all.count.formatted()).font(.caption.bold()).foregroundStyle(.secondary)
          Spacer()
          if all.count > 2 {
            Button(expanded ? l.t("收起", "Show less") : l.t("展开全部", "Show all")) {
              expanded.toggle()
            }.font(.subheadline).buttonStyle(.borderless)
          }
        }
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 16, alignment: .leading),
            count: wide ? 2 : 1), spacing: 8
        ) {
          ForEach(all.prefix(expanded ? all.count : 2)) { notice in
            NavigationLink {
              destination(notice)
            } label: {
              HStack(spacing: 11) {
                Image(systemName: notice.tool.icon).foregroundStyle(
                  notice.urgent ? Color.red : .orange
                )
                .frame(width: 34, height: 34)
                .background((notice.urgent ? Color.red : .orange).opacity(0.11), in: .circle)
                VStack(alignment: .leading, spacing: 3) {
                  Text(notice.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .truncationMode(.middle)
                  Text(notice.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
              }.frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(.plain)
          }
        }
      }.dashboardPanel()
    }
  }

  @ViewBuilder private func destination(_ notice: Notice) -> some View {
    if case .resource(let kind) = notice.tool, let api = account.api(kind.service),
      notice.row != .null
    {
      let endpoint = Endpoint(kind, api: api)
      let build = notice.row["latest_deployment"]
      if kind == .pages, !build["id"].string.isEmpty, let path = try? endpoint.itemPath(notice.row)
      {
        ResourceDetail(
          account: account, endpoint: Endpoint(.pageBuilds, api: api, parent: path),
          row: build, changed: reload)
      } else {
        ResourceDetail(account: account, endpoint: endpoint, row: notice.row, changed: reload)
      }
    } else if notice.tool == .tunnel, let api = account.api(.tunnel) {
      TNDetail(
        api: api, accountID: account.accountID,
        tunnel: TNItem(id: notice.row["id"].string, value: ["name": notice.name]))
    } else {
      notice.tool.destination(account)
    }
  }
}
