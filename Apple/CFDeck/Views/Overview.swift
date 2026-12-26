import SwiftUI

struct DashboardBackdrop: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var opaque
  var body: some View {
    ZStack {
      Color(uiColor: .systemGroupedBackground)
      if !opaque {
        RadialGradient(
          colors: [.blue.opacity(scheme == .dark ? 0.24 : 0.14), .clear],
          center: .topLeading, startRadius: 0, endRadius: 525)
        RadialGradient(
          colors: [.indigo.opacity(0.14), .clear],
          center: .bottomLeading, startRadius: 0, endRadius: 440)
        RadialGradient(
          colors: [.orange.opacity(0.10), .clear],
          center: .topTrailing, startRadius: 0, endRadius: 450)
      }
    }.ignoresSafeArea().allowsHitTesting(false)
  }
}

extension View {
  func dashboardPanel(inset: CGFloat = 18) -> some View {
    padding(inset)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 23))
      .overlay(
        RoundedRectangle(cornerRadius: 23).strokeBorder(.primary.opacity(0.055), lineWidth: 1)
      )
      .shadow(color: .black.opacity(0.035), radius: 8, y: 3)
  }
}

struct OverviewLink<Label: View>: View {
  let account: Account
  let tool: Tool
  @ViewBuilder var label: () -> Label
  var body: some View {
    #if targetEnvironment(macCatalyst)
      Button {
        NavigationState.shared.tab = .tool(tool)
      } label: {
        label().contentShape(.rect)
      }
      .buttonStyle(.plain)
    #else
      NavigationLink {
        tool.destination(account)
      } label: {
        label().contentShape(.rect)
      }
      .buttonStyle(.plain)
    #endif
  }
}

struct SummaryItem {
  let tool: Tool
  var rows = [JSON]()
  var count: String?
  var reading: UsageReading?
  var activity: WorkerActivity?
  var renewals = [DomainRenewal]()
  var issue: String?
  var analyticsIssue: String?

  static func load(tool: Tool, api: API, date: Date) async -> Self {
    var item = Self(tool: tool)
    do {
      switch tool {
      case .resource(let kind):
        if [.zones, .pages, .workers, .registrar].contains(kind) {
          item.rows = try await api.overviewRows(kind)
          item.count = item.rows.count.formatted()
          if kind == .registrar {
            item.renewals = item.rows.compactMap { DomainRenewal($0, now: date) }.sorted { $0.date < $1.date }
            item.rows = []
          }
        } else {
          let page = try await Endpoint(kind, api: api).page()
          item.count =
            page.total?.formatted() ?? page.rows.count.formatted() + (page.more ? "+" : "")
        }
      case .ai:
        item.reading = try await UsageMetric.neurons.read(api: api, at: date)
      case .tunnel:
        let rows = try await tnList(
          api, path: api.root + "/cfd_tunnel", query: ["is_deleted": "false"])
        item.rows = rows.map { row in
          [
            "id": .string(row.id), "name": .string(row.name),
            "status": .string(row.value["status"] as? String ?? ""),
          ]
        }
      default: break
      }
    } catch { item.issue = error.localizedDescription }
    if tool == .resource(.workers), !Task.isCancelled {
      do { item.activity = try await WorkerActivity.read(api: api, at: date) } catch {
        item.analyticsIssue = error.localizedDescription
      }
    }
    return item
  }
}

struct Overview: View {
  let account: Account
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var items = [Tool: SummaryItem]()
  @State private var editing = false
  @State private var checking: Zone?
  @State private var error = ""
  @State private var refreshed: Date?
  @State private var loading = false
  @State private var expanded = false

  private var tools: [Tool] {
    [
      .resource(.zones), .tunnel, .resource(.buckets), .resource(.workers), .resource(.pages),
      .resource(.gateways), .resource(.registrar), .ai,
    ]
    .filter { $0.service.flatMap { account.api($0) } != nil }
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

  private var sites: [JSON] { items[.resource(.zones)]?.rows ?? [] }
  private var renewals: [DomainRenewal] {
    items[.resource(.registrar)]?.renewals ?? []
  }
  private var activity: WorkerActivity? { items[.resource(.workers)]?.activity }
  private var resources: [Tool] {
    [.resource(.workers), .resource(.pages), .resource(.buckets), .resource(.gateways)]
      .filter { tools.contains($0) }
  }
  private var issues: [String] {
    tools.flatMap { tool -> [String] in
      guard let item = items[tool] else { return [] }
      return [
        item.issue.map { tool.title(l) + " · " + $0 },
        item.analyticsIssue.map { l.t("Workers 统计", "Workers analytics") + " · " + $0 },
      ]
      .compactMap { $0 }
    }
  }

  var body: some View {
    GeometryReader { geometry in
      let wide = geometry.size.width >= 790 && !type.isAccessibilitySize
      let gap: CGFloat = wide ? 18 : 14
      let pair =
        wide
        ? AnyLayout(HStackLayout(alignment: .top, spacing: gap))
        : AnyLayout(VStackLayout(spacing: gap))
      ScrollView {
        VStack(alignment: .leading, spacing: gap) {
          header
          if account.tokens.isEmpty { ConfigureAccount(account: account) }
          if !error.isEmpty { Text(error).foregroundStyle(.red) }
          if refreshed == nil && !tools.isEmpty {
            ProgressView().frame(maxWidth: .infinity, minHeight: 180)
          }
          if let refreshed {
            AttentionPanel(account: account, items: items, renewals: renewals, reload: reload, wide: wide)
            let traffic = !sites.isEmpty
            let health =
              items[.tunnel] != nil || items[.ai] != nil || items[.resource(.zones)] != nil
              || activity != nil
            pair {
              if let api = account.api(.domains), traffic {
                TrafficCard(api: api, sites: sites, refreshed: refreshed)
              }
              if health {
                status.frame(width: wide && traffic ? min(400, geometry.size.width * 0.37) : nil)
              }
            }
            if !resources.isEmpty { resourceGrid(wide: wide) }
            pair {
              if !sites.isEmpty { domains }
              if !renewals.isEmpty { expirations }
            }
          }
          if !shortcuts.isEmpty {
            let columns = min(shortcuts.count, type.isAccessibilitySize ? 1 : wide ? 4 : 2)
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
              spacing: 10
            ) {
              ForEach(shortcuts) { tool in
                OverviewLink(account: account, tool: tool) {
                  Label(tool.title(l), systemImage: tool.icon)
                    .font(.subheadline.weight(.medium)).foregroundStyle(.primary, tool.color)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.thinMaterial, in: .capsule)
                }
              }
            }
          }
          if !issues.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
              ForEach(issues, id: \.self) { issue in
                Text(issue).font(.footnote).textSelection(.enabled).padding(.top, 8)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
              Button(l.t("重试", "Retry")) { reload() }.disabled(loading)
            } label: {
              Label(
                l.t("有 \(issues.count) 项数据未加载", "\(issues.count) data sources unavailable"),
                systemImage: "exclamationmark.triangle")
            }.dashboardPanel()
          }
        }
        .padding(.horizontal, wide ? 26 : 16).padding(.top, 12).padding(.bottom, 28)
        .frame(maxWidth: 1500).frame(maxWidth: .infinity)
      }
      .refreshable { await refresh() }
    }
    #if !targetEnvironment(macCatalyst)
      .background(DashboardBackdrop())
    #endif
    .navigationTitle(l.t("概览", "Overview")).navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(.hidden, for: .navigationBar)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button(l.t("编辑账户", "Edit account"), systemImage: "slider.horizontal.3") { editing = true }
        Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { reload() }
          .disabled(loading)
      }
    }
    .sheet(item: $checking) { site in
      PublicDNSCheck(name: site.name, type: "A", proxy: account.effectiveProxy)
    }
    .sheet(isPresented: $editing) { AccountEditor(account: account) { editing = false } }
    .task {
      if Date().timeIntervalSince(refreshed ?? .distantPast) > 60 { await refresh() }
    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Menu {
        ForEach(session.workspace.accounts) { item in
          Button {
            do { try session.persist { $0.selected = item.id } } catch {
              self.error = error.localizedDescription
            }
          } label: {
            if item.id == account.id {
              Label(item.label, systemImage: "checkmark")
            } else {
              Text(item.label)
            }
          }
        }
      } label: {
        HStack(spacing: 8) {
          Text(account.label).font(.title.bold()).lineLimit(1)
          Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).foregroundStyle(
            .secondary)
        }.frame(minHeight: 44).contentShape(.rect)
      }.buttonStyle(.plain).menuIndicator(.hidden).accessibilityIdentifier("accountMenu")
      Spacer(minLength: 0)
      if loading {
        ProgressView().controlSize(.small)
      } else if let refreshed {
        HStack(spacing: 4) {
          Text(l.t("更新于", "Updated"))
          Text(refreshed, style: .time)
        }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
      }
    }.padding(.horizontal, 3)
  }

  private var status: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text(l.t("运行状态", "Service health")).font(.headline)
      let layout =
        type.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
      layout {
        if let item = items[.resource(.zones)] {
          ring(
            item, active: sites.filter(\.siteIsActive).count, color: .blue,
            title: l.t("生效域名", "Active domains"))
        }
        if let item = items[.tunnel] {
          ring(
            item, active: item.rows.filter { $0["status"].string == "healthy" }.count,
            color: .teal, title: l.t("健康隧道", "Healthy tunnels"))
        }
      }
      if let activity {
        Divider()
        OverviewLink(account: account, tool: .resource(.workers)) {
          HStack {
            Text("Workers · 24h").font(.subheadline.weight(.medium))
            Spacer()
            Text(
              l.t("\(activity.requests.formatted()) 次调用", "\(activity.requests.formatted()) calls"))
            Text(l.t("\(activity.errors.formatted()) 错误", "\(activity.errors.formatted()) errors"))
              .foregroundStyle(activity.errors > 0 ? Color.red : .secondary)
          }.font(.caption).monospacedDigit()
        }
      }
      if let item = items[.ai] {
        Divider()
        OverviewLink(account: account, tool: .ai) {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text("Workers AI").font(.subheadline.weight(.medium))
              Spacer()
              Text(l.t("今日免费额度 · UTC", "Daily allowance · UTC"))
                .font(.caption).foregroundStyle(.secondary)
            }
            if case .neurons(let used) = item.reading {
              ProgressView(value: min(1, NSDecimalNumber(decimal: used).doubleValue / 10_000))
                .tint(.purple)
              Text(
                l.t(
                  "已用 \(used.formatted()) · 剩余 \(max(0, 10000 - used).formatted()) Neurons",
                  "\(used.formatted()) used · \(max(0, 10000 - used).formatted()) neurons left")
              )
              .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else if item.reading == .noRecords {
              Text(l.t("今日暂无 Workers AI 用量记录", "No Workers AI usage recorded today"))
                .font(.footnote).foregroundStyle(.secondary)
            } else {
              Text(l.t("用量未加载", "Usage unavailable")).font(.footnote).foregroundStyle(.secondary)
            }
          }
        }
      }
    }.dashboardPanel()
  }

  private func ring(_ item: SummaryItem, active: Int, color: Color, title: String) -> some View {
    let total = item.rows.count
    let fraction = total == 0 ? 0 : Double(active) / Double(total)
    return OverviewLink(account: account, tool: item.tool) {
      VStack(spacing: 9) {
        ZStack {
          Circle().stroke(
            total > active ? Color.orange.opacity(0.5) : Color.secondary.opacity(0.13),
            lineWidth: 9)
          Circle().trim(from: 0, to: fraction)
            .stroke(color.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
            .rotationEffect(.degrees(-90))
          if item.issue != nil {
            Text("—").foregroundStyle(.secondary)
          } else {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
              Text(active.formatted()).font(.title2.bold())
              Text("/\(total)").font(.caption).foregroundStyle(.secondary)
            }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(7)
          }
        }.frame(width: 84, height: 84).padding(.vertical, 5)
        HStack(spacing: 5) {
          Text(title).font(.subheadline.weight(.medium))
          chevron
        }
      }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
  }

  private func resourceGrid(wide: Bool) -> some View {
    let n = min(resources.count, type.isAccessibilitySize ? 1 : wide ? 4 : 2)
    return LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: n), spacing: 12
    ) {
      ForEach(resources) { tool in
        OverviewLink(account: account, tool: tool) {
          HStack(spacing: 9) {
            Image(systemName: tool.icon).font(.body.weight(.semibold)).foregroundStyle(tool.color)
              .frame(width: 32, height: 32).background(tool.color.opacity(0.12), in: .circle)
            Text(tool.title(l)).font(.subheadline.weight(.medium)).fixedSize(
              horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(items[tool]?.count ?? "—").font(.title3.bold()).monospacedDigit()
              .lineLimit(1).minimumScaleFactor(0.6)
          }.frame(minHeight: 42).dashboardPanel(inset: 13)
        }
      }
    }
  }

  private var domains: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionHeader(l.t("域名", "Domains"), tool: .resource(.zones))
      ForEach(sites.prefix(4), id: \.self) { site in
        if let api = account.api(.domains) {
          HStack(spacing: 12) {
            NavigationLink {
              ResourceDetail(
                account: account, endpoint: Endpoint(.zones, api: api), row: site, changed: reload)
            } label: {
              HStack(spacing: 9) {
                Circle().fill(site.siteIsActive ? .green : .orange).frame(width: 8, height: 8)
                Text(site["name"].string).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(site.siteStatus(l)).font(.caption).foregroundStyle(.secondary)
                chevron
              }.frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(.plain)
            Button {
              checking = Zone(
                id: site["id"].string, name: site["name"].string, status: site["status"].string)
            } label: {
              Label(l.t("检查解析", "Check DNS"), systemImage: "network")
                .font(.caption.weight(.medium)).frame(minHeight: 44)
            }.buttonStyle(.borderless).accessibilityIdentifier("lookup-" + site["id"].string)
          }
        }
      }
    }.dashboardPanel()
  }

  private var expirations: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionHeader(l.t("域名到期", "Domain renewals"), tool: .resource(.registrar))
      ForEach(renewals.prefix(4)) { renewal in
        if let api = account.api(.registrar) {
          NavigationLink {
            ResourceDetail(
              account: account, endpoint: Endpoint(.registrar, api: api), row: renewal.row,
              changed: reload)
          } label: {
            HStack(spacing: 8) {
              Text(renewal.id).lineLimit(1).truncationMode(.middle)
              Spacer()
              Text(renewal.date, format: .dateTime.year().month(.twoDigits).day())
                .font(.caption).foregroundStyle(.secondary)
              if renewal.days <= 30 {
                Text(renewal.countdown(l)).font(.caption.weight(.semibold))
                  .foregroundStyle(renewal.days <= 7 ? Color.red : .orange)
              }
              chevron
            }.monospacedDigit().frame(minHeight: 44).contentShape(.rect)
          }.buttonStyle(.plain)
        }
      }
    }.dashboardPanel()
  }

  private func sectionHeader(_ title: String, tool: Tool) -> some View {
    OverviewLink(account: account, tool: tool) {
      HStack {
        Text(title).font(.headline)
        Spacer()
        Text(l.t("全部", "See all")).font(.subheadline).foregroundStyle(.secondary)
        chevron
      }.padding(.bottom, 8)
    }
  }
  private var chevron: some View {
    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
  }

  private func reload() { Task { await refresh() } }

  private func refresh() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    let now = Date()
    let initialLoad = refreshed == nil
    var results = [Tool: SummaryItem]()
    await withTaskGroup(of: SummaryItem.self) { group in
      for tool in tools {
        guard let product = tool.service, let api = account.api(product) else { continue }
        group.addTask { await SummaryItem.load(tool: tool, api: api, date: now) }
      }
      for await item in group where !Task.isCancelled {
        results[item.tool] = item
        // 慢服务不应阻塞首屏。刷新已有数据时则整批切换，避免混用两次统计。
        if initialLoad {
          items[item.tool] = item
          refreshed = now
        }
      }
    }
    guard !Task.isCancelled else {
      if initialLoad { refreshed = nil }
      return
    }
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
      items = results
      refreshed = now
    }
  }
}
