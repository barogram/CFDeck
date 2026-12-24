import SwiftUI

private struct SummaryItem: Identifiable {
  var id: Tool { tool }
  let tool: Tool
  var count: String
  var issue: String?
  var samples = [JSON]()
}

struct Overview: View {
  let account: Account
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.horizontalSizeClass) private var width
  private var columns: [GridItem] {
    let maximum = type.isAccessibilitySize ? 1 : (width == .regular && tools.count != 4 ? 3 : 2)
    return Array(repeating: GridItem(.flexible(), spacing: 12), count: min(maximum, tools.count))
  }
  @State private var items = [Tool: SummaryItem]()
  @State private var editing = false
  @State private var error = ""
  @State private var refreshed: Date?
  @State private var loading = false
  private var tools: [Tool] {
    [
      .resource(.zones), .tunnel, .resource(.buckets), .resource(.workers), .resource(.pages),
      .resource(.gateways),
    ]
    .filter { $0.service.flatMap { account.api($0) } != nil }
  }
  var body: some View {
    List {
      Section {
        HStack(spacing: 14) {
          Image("Mark").resizable().frame(width: 50, height: 50).clipShape(.rect(cornerRadius: 13))
          VStack(alignment: .leading, spacing: 4) {
            Menu {
              ForEach(session.workspace.accounts) { item in
                Button {
                  switchTo(item)
                } label: {
                  if item.id == account.id {
                    Label(item.label, systemImage: "checkmark")
                  } else {
                    Text(item.label)
                  }
                }
              }
            } label: {
              HStack {
                Text(account.label).font(.title2.bold()).lineLimit(2)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
              }
            }.foregroundStyle(.primary).buttonStyle(.borderless).accessibilityIdentifier(
              "accountMenu")
            if let refreshed {
              HStack(spacing: 4) {
                Text(l.t("上次刷新", "Last refreshed"))
                Text(refreshed, style: .time)
              }.font(.caption).foregroundStyle(.secondary)
            } else {
              Text("Cloudflare").foregroundStyle(.secondary).font(.caption)
            }
          }
          Spacer()
          Button {
            editing = true
          } label: {
            Image(systemName: "slider.horizontal.3")
          }
          .buttonStyle(.glass).accessibilityLabel(l.t("编辑账户", "Edit account"))
        }.padding(.vertical, 4)
      }
      if account.tokens.isEmpty {
        Section { ConfigureAccount(account: account) }
      }
      if !tools.isEmpty {
        Section {
          LazyVGrid(columns: columns, spacing: 12) {
            ForEach(tools) { tool in
              NavigationLink {
                tool.destination(account)
              } label: {
                tile(tool)
              }
              .buttonStyle(.plain).navigationLinkIndicatorVisibility(.hidden)
            }
          }
        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
      }
      if let sites = items[.resource(.zones)]?.samples, !sites.isEmpty,
        let api = account.api(.domains)
      {
        Section(l.t("站点", "Sites")) {
          ForEach(sites.prefix(4), id: \.self) { row in
            NavigationLink {
              ResourceDetail(account: account, endpoint: Endpoint(.zones, api: api), row: row) {
                Task { await refresh() }
              }
            } label: {
              HStack {
                Circle().fill(row["status"].string == "active" ? .green : .orange).frame(
                  width: 8, height: 8)
                Text(row["name"].string).font(.body.monospaced())
                Spacer()
                Text(row["status"].string).foregroundStyle(.secondary).font(.caption)
              }
            }
          }
        }
      }
      if let registrations = items[.resource(.registrar)]?.samples, !registrations.isEmpty {
        Section(l.t("最早到期", "Next expirations")) {
          ForEach(registrations.prefix(3), id: \.self) { row in
            LabeledContent(
              Resource.registrar.title(row),
              value: String(row.first("registry_expires_at", "expires_at", "expires_on").prefix(10))
            ).monospacedDigit()
          }
        }
      }
      Section(l.t("常用操作", "Shortcuts")) {
        ForEach(shortcuts) { tool in
          NavigationLink {
            tool.destination(account)
          } label: {
            Label(tool.title(l), systemImage: tool.icon).tint(tool.color)
          }
        }
      }
      if let api = account.api(.inference) {
        UsageCard(api: api, accountID: account.accountID, metric: .neurons).id(refreshed)
      }
      ForEach(
        items.values.filter { $0.issue != nil }.sorted { $0.tool.title(l) < $1.tool.title(l) }
      ) { item in
        Section(item.tool.title(l)) {
          Text(item.issue ?? "").font(.footnote).foregroundStyle(.secondary)
        }
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle(l.t("概览", "Overview"))
    .toolbar {
      Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await refresh() } }
        .disabled(loading)
    }
    .sheet(isPresented: $editing) { AccountEditor(account: account) }
    .refreshable { await refresh() }
    .task {
      if refreshed == nil || Date().timeIntervalSince(refreshed ?? .distantPast) > 60 {
        await refresh()
      }
    }
  }
  private var shortcuts: [Tool] {
    var result: [Tool] = [.dns, .mail, .redirects, .ai].filter {
      $0.service.flatMap { account.api($0) } != nil
    }
    if let c = account.connections[.r2], !c.resource.isEmpty { result.insert(.objects, at: 0) }
    result += Integration.allCases.filter { $0 != .r2 && account.connections[$0] != nil }.map(
      Tool.integration)
    return result
  }
  private func switchTo(_ item: Account) {
    do { try session.persist { $0.selected = item.id } } catch {
      self.error = error.localizedDescription
    }
  }
  private func tile(_ tool: Tool) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Image(systemName: tool.icon).font(.title3.weight(.semibold)).foregroundStyle(tool.color)
        Spacer()
        Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
      }
      Text(items[tool]?.count ?? "—").font(.title.bold().monospacedDigit()).contentTransition(
        .numericText()
      )
      .redacted(reason: loading && items[tool] == nil ? .placeholder : [])
      Text(tool == .tunnel ? l.t("健康隧道 / 总数", "Healthy / total") : tool.title(l)).font(
        .subheadline.weight(.medium)
      ).foregroundStyle(.secondary)
    }
    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    .overlay {
      RoundedRectangle(cornerRadius: 22).fill(
        LinearGradient(
          colors: [tool.color.opacity(0.11), .clear], startPoint: .topTrailing, endPoint: .center))
    }
    .accessibilityElement(children: .combine)
  }
  private func refresh() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    await withTaskGroup(of: SummaryItem.self) { group in
      for tool in tools + [.resource(.registrar)] {
        guard let product = tool.service, let api = account.api(product) else { continue }
        group.addTask {
          do {
            if case .resource(let kind) = tool {
              let page = try await Endpoint(kind, api: api).page()
              let count =
                page.total.map(String.init) ?? (String(page.rows.count) + (page.more ? "+" : ""))
              return SummaryItem(tool: tool, count: count, samples: Array(page.rows.prefix(4)))
            }
            let rows = try await tnList(
              api, path: api.root + "/cfd_tunnel", query: ["is_deleted": "false"])
            let live = rows.filter { ($0.value["status"] as? String) == "healthy" }.count
            return SummaryItem(tool: tool, count: "\(live) / \(rows.count)")
          } catch { return SummaryItem(tool: tool, count: "—", issue: error.localizedDescription) }
        }
      }
      for await item in group where !Task.isCancelled {
        withAnimation(.snappy) { items[item.tool] = item }
      }
    }
    if !Task.isCancelled { refreshed = Date() }
  }
}
