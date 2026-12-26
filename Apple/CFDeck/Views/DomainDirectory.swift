import SwiftUI

extension RoutingState {
  func label(_ l: Locale) -> String {
    switch self {
    case .enabled: return l.t("已启用", "Enabled")
    case .disabled: return l.t("已停用", "Disabled")
    case .unconfigured: return l.t("未配置", "Not configured")
    case .misconfigured: return l.t("配置异常", "Misconfigured")
    case .unlocked: return l.t("DNS 未锁定", "DNS unlocked")
    case .unknown: return l.t("状态未知", "Unknown")
    }
  }

  var color: Color {
    switch self {
    case .enabled: return .green
    case .misconfigured: return .red
    case .unlocked: return .orange
    default: return .secondary
    }
  }
}

struct DomainDirectory: View {
  let account: Account
  var mail = false
  @Environment(\.locale) private var l
  @Environment(\.horizontalSizeClass) private var width
  @State private var query = ""
  @State private var entries = [DomainEntry]()
  @State private var readings = [String: DomainReading]()
  @State private var issues = [String]()
  @State private var limit = 25
  @State private var registrationFailed = false
  @State private var loaded = false
  @State private var busy = false
  @State private var adding = false
  @State private var finding = false
  @State private var revision = 0
  @State private var registeredOnly: Bool

  init(account: Account, mail: Bool = false, registeredOnly: Bool = false) {
    self.account = account
    self.mail = mail
    _registeredOnly = State(
      initialValue: registeredOnly && account.api(.registrar) != nil && account.api(.domains) != nil
    )
  }
  @State private var shortcut: Shortcut?
  @State private var now = Date()

  private struct Batch: Equatable {
    let date: Date
    let names: [String]
  }
  private enum Shortcut: Hashable {
    case dns(DomainEntry)
    case renewal(DomainEntry)
  }
  private var domains: API? { account.api(.domains) }
  private var registrar: API? { account.api(.registrar) }
  private var filtered: [DomainEntry] {
    let term = query.trimmed
    return entries.filter {
      (!registeredOnly || $0.registration != nil)
        && (term.isEmpty || $0.name.localizedCaseInsensitiveContains(term))
    }
  }

  var body: some View {
    let matches = filtered
    let visible = Array(matches.prefix(limit))
    List {
      if !mail, let domains { ReadOnlyNotice(api: domains) }
      if !issues.isEmpty {
        Section {
          Text(issues.joined(separator: "\n")).foregroundStyle(.secondary).font(.footnote)
          Button(l.t("重试", "Retry")) { reload() }.disabled(busy)
        }
      }
      if !mail {
        actions
      }
      if !visible.isEmpty {
        summary(visible)
        Section {
          // 仅调整展示顺序，避免异步返回改变加载任务的标识。
          ForEach(mail ? visible.sorted {
            readings[$0.id]?.routing == .enabled && readings[$1.id]?.routing != .enabled
          } : visible) { entry in
            HStack(spacing: 14) {
              NavigationLink {
                detail(entry).onDisappear { invalidate(entry) }
              } label: {
                DomainRow(entry: entry, reading: readings[entry.id], mail: mail,
                  registrationsLoaded: registrar != nil && !registrationFailed)
              }
              if width == .regular {
                if domains != nil {
                  Button("DNS") { shortcut = .dns(entry) }
                    .buttonStyle(.borderless).font(.callout)
                    .disabled(entry.site == nil).opacity(entry.site == nil ? 0 : 1)
                    .accessibilityHidden(entry.site == nil)
                }
                if !mail && !registeredOnly && registrar != nil {
                  Button(l.t("续费设置", "Renewal")) { shortcut = .renewal(entry) }
                    .buttonStyle(.borderless).font(.callout).fixedSize()
                    .disabled(entry.registration == nil || entry.site == nil)
                    .opacity(entry.registration == nil || entry.site == nil ? 0 : 1)
                    .accessibilityHidden(entry.registration == nil || entry.site == nil)
                }
              }
              if !mail && !registeredOnly, let domains, domains.allowWrites {
                if let site = entry.site {
                  ConfirmRowDeletion(name: entry.name, resource: l.t("站点及其 DNS 配置", "Site and DNS settings")) { typed in
                    try await Endpoint(.zones, api: domains).remove(site, confirmation: typed)
                    reload()
                  }.disabled(busy)
                } else {
                  Color.clear.frame(width: 32, height: 1).accessibilityHidden(true)
                }
              }
            }
            .contextMenu { shortcuts(entry) }
            .swipeActions(edge: .leading, allowsFullSwipe: false) { shortcuts(entry) }
          }
          if visible.count < matches.count {
            Button(l.t("载入更多", "Load more")) { limit += 25 }
          }
        } header: {
          if matches.count > visible.count || !query.isEmpty {
            Text(
              l.t(
                "显示 \(visible.count) / \(matches.count) 个域名",
                "Showing \(visible.count) of \(matches.count) domains"))
          }
        }
      } else if busy {
        ProgressView().frame(maxWidth: .infinity)
      } else if loaded && (!query.isEmpty || issues.isEmpty) {
        if !query.isEmpty {
          ContentUnavailableView.search(text: query)
        } else if registeredOnly {
          ContentUnavailableView(
            l.t("本账户暂无注册域名", "No registrations in this account"), systemImage: "globe")
        } else {
          EmptyResource(title: l.t("暂无站点", "No sites"), systemImage: "globe") {
            if domains != nil {
              addSite
            } else {
              NavigationLink(l.t("配置站点凭证", "Set up site credentials")) {
                ConfigureAccount(account: account, feature: Product.domains.rawValue)
              }
            }
          }
        }
      }
    }
    .listSectionSpacing(.compact)
    .navigationTitle(mail ? l.t("邮件路由", "Email Routing") : l.t("域名与站点", "Domains & sites"))
    .navigationSubtitle(mail ? l.t("转发规则与收件地址", "Forwarding rules and destinations")
      : l.t("DNS、注册与续费", "DNS, registration and renewal"))
    .searchable(text: $query, prompt: l.t("搜索域名", "Search domains"))
    .onChange(of: query) { limit = 25 }
    .toolbar {
      Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { reload() }.disabled(busy)
      if !mail && domains != nil { addSite }
    }
    .sheet(isPresented: $adding) {
      if let domains {
        ResourceEditor(endpoint: Endpoint(.zones, api: domains), row: nil) { reload() }
      }
    }
    .navigationDestination(isPresented: $finding) {
      if let registrar {
        DomainSearchView(api: registrar)
      } else {
        ConfigureAccount(account: account, feature: "Registrar")
      }
    }
    .navigationDestination(item: $shortcut) { target in
      switch target {
      case .dns(let entry):
        if let domains, let site = entry.site {
          DNSBrowser(api: domains, zone: site.zone).onDisappear {
            invalidate(entry)
          }
        }
      case .renewal(let entry):
        if let registrar, let row = entry.registration {
          ResourceDetail(
            account: account, endpoint: Endpoint(.registrar, api: registrar), row: row,
            changed: reload)
        }
      }
    }
    .refreshable { await load() }
    .task(id: revision) { if !loaded { await load() } }
    .task(id: Batch(date: now, names: visible.map(\.id))) { await fill(visible) }
  }

  @ViewBuilder private var addSite: some View {
    if let domains {
      WriteButton(api: domains, title: l.t("添加站点…", "Add site…"), resume: true) { adding = true }
        .accessibilityIdentifier("addResource")
    }
  }

  private var actions: some View {
    Section {
      if registrar != nil && domains != nil {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            scope.fixedSize()
            findDomain()
          }
          HStack(spacing: 8) {
            scope
            findDomain(iconOnly: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        findDomain()
      }
    }
  }

  private var scope: some View {
    Picker(l.t("范围", "Scope"), selection: $registeredOnly) {
      Text(l.t("全部域名", "All domains")).tag(false)
      Text(l.t("在本账户注册", "Registered here")).tag(true)
    }
    .pickerStyle(.segmented)
    .onChange(of: registeredOnly) { limit = 25 }
  }

  private func findDomain(iconOnly: Bool = false) -> some View {
    let title = l.t("查找域名", "Find a domain")
    return Button {
      finding = true
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "magnifyingglass")
        if !iconOnly { Text(title).lineLimit(1) }
      }
      .font(.subheadline.weight(.medium))
      .padding(.horizontal, 12)
      .frame(minWidth: 44, minHeight: 32)
      .background(.tint.opacity(0.12), in: Capsule())
      .frame(minHeight: 44)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .foregroundStyle(.tint)
    .fixedSize()
    .accessibilityLabel(title)
    .accessibilityIdentifier("findDomain")
  }

  @ViewBuilder private func detail(_ entry: DomainEntry) -> some View {
    if mail, let api = account.api(.email), let site = entry.site {
      EmailRouting(api: api, accountID: account.accountID, zone: site.zone)
    } else if let domains, let site = entry.site, !registeredOnly {
      ResourceDetail(
        account: account, endpoint: Endpoint(.zones, api: domains), row: site,
        changed: reload, registration: entry.registration)
    } else if let registrar, let row = entry.registration {
      ResourceDetail(
        account: account, endpoint: Endpoint(.registrar, api: registrar), row: row, changed: reload)
    }
  }

  @ViewBuilder private func shortcuts(_ entry: DomainEntry) -> some View {
    if entry.site != nil, domains != nil {
      Button(l.t("DNS 记录", "DNS records"), systemImage: "network") { shortcut = .dns(entry) }
    }
    if entry.registration != nil {
      Button(l.t("续费设置", "Renewal settings"), systemImage: "calendar") {
        shortcut = .renewal(entry)
      }
    }
  }

  private func summary(_ rows: [DomainEntry]) -> some View {
    let values = rows.compactMap { readings[$0.id] }
    let complete = values.count == rows.count
    let sites = rows.filter { $0.site != nil }
    let failed = values.filter { !$0.issues.isEmpty }
    let metrics: [(String, String)]
    if mail {
      let rules = values.compactMap(\.rules)
      let known = complete && values.allSatisfy { $0.routingEnabled != nil }
      let counted = complete && rules.count == rows.count
      metrics = [
        (l.t("域名", "Domains"), rows.count.formatted()),
        (
          l.t("路由已启用", "Routing on"),
          known ? values.filter { $0.routingEnabled == true }.count.formatted() : "—"
        ),
        (l.t("规则总数", "Rules"), counted ? rules.reduce(0) { $0 + $1.total }.formatted() : "—"),
        (
          l.t("启用规则", "Enabled rules"),
          counted ? rules.reduce(0) { $0 + $1.enabled }.formatted() : "—"
        ),
      ]
    } else {
      let counts = values.compactMap(\.records)
      let expiring = values.compactMap(\.renewal).filter { (0...30).contains($0.days) }.count
      let expiries = values.compactMap(\.renewal).count
      metrics = [
        (
          l.t("生效站点", "Active sites"),
          sites.isEmpty
            ? "—" : "\(sites.filter { $0.site?.siteIsActive == true }.count)/\(sites.count)"
        ),
        (
          l.t("DNS 记录", "DNS records"),
          counts.count == sites.count && !sites.isEmpty ? counts.reduce(0, +).formatted() : "—"
        ),
        (
          l.t("本账户注册", "Registered here"),
          registrar == nil || registrationFailed
            ? "—" : rows.filter { $0.registration != nil }.count.formatted()
        ),
        (
          l.t("30 天内到期", "Due in 30 days"),
          expiries == 0 || !complete
            ? "—"
            : expiries == rows.count
              ? expiring.formatted()
              : expiring > 0 ? "≥\(expiring)" : "—"
        ),
      ]
    }
    return Section {
      ListMetricStrip(metrics: metrics)
    } header: {
      if filtered.count > rows.count || !query.isEmpty {
        Text(l.t("当前列表汇总", "Summary of displayed domains"))
      }
    } footer: {
      if !complete {
        Text(l.t("读取中 \(values.count)/\(rows.count)", "Loading \(values.count)/\(rows.count)"))
      } else if !failed.isEmpty || (!mail && values.contains { $0.renewal == nil }) {
        let count = values.compactMap(\.renewal).count
        if !mail && values.contains(where: { $0.lookupDenied }) {
          Text(
            l.t(
              "Cloudflare 未授权查询外部注册商。请检查 Registrar 凭证的 Intel Read 权限及账户访问范围",
              "Cloudflare denied external lookups. Check Intel Read and account access on the Registrar credential."))
        }
        if !mail && sites.count > values.compactMap(\.records).count {
          Text(
            l.t(
              "部分 DNS 记录数无法读取，请检查域名的 DNS 读取权限或重试",
              "Some DNS counts are unavailable. Check DNS Read access or try again."))
        }
        Text(
          mail
            ? l.t(
              "\(failed.count) 个域名的部分信息未能读取，点进域名查看",
              "Incomplete data for \(failed.count) domains. Open a domain for details.")
            : l.t(
              "已取得 \(count)/\(rows.count) 个到期日。— 表示数据不可用",
              "Expiry known for \(count) of \(rows.count). A dash means unavailable."))
      }
    }
  }

  private func invalidate(_ entry: DomainEntry) {
    readings.removeValue(forKey: entry.id)
    now = Date()
  }

  private func reload() {
    revision += 1
    loaded = false
  }

  private func fetch(_ api: API?, _ kind: Resource) async -> ([JSON], String?) {
    guard let api else { return ([], nil) }
    do { return (try await api.overviewRows(kind), nil) } catch {
      return ([], error.localizedDescription)
    }
  }

  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    async let zones = fetch(mail ? account.api(.email) : domains, .zones)
    async let registrations = fetch(mail ? nil : registrar, .registrar)
    let (sites, records) = await (zones, registrations)
    guard !Task.isCancelled else { return }
    issues = [
      sites.1.map { l.t("站点 · ", "Sites · ") + $0 },
      records.1.map { "Registrar · " + $0 },
    ].compactMap { $0 }
    registrationFailed = records.1 != nil
    readings.removeAll()
    entries = DomainEntry.merge(sites: sites.0, registrations: records.0)
    loaded = true
    now = Date()
  }

  private func fill(_ rows: [DomainEntry]) async {
    let apiAccount = account
    let email = mail
    let start = now
    var lookupAllowed = !readings.values.contains { $0.lookupDenied }
    var missing = rows.filter { readings[$0.id] == nil }.makeIterator()
    await withTaskGroup(of: (String, DomainReading).self) { group in
      func submit(_ entry: DomainEntry) {
        let lookup = lookupAllowed
        group.addTask {
          (
            entry.id,
            await DomainReading.read(
              entry, account: apiAccount, mail: email, now: start,
              lookupAllowed: lookup)
          )
        }
      }
      for _ in 0..<4 { if let entry = missing.next() { submit(entry) } }
      for await (key, result) in group {
        guard !Task.isCancelled, start == now else {
          group.cancelAll()
          return
        }
        readings[key] = result
        if result.lookupDenied { lookupAllowed = false }
        if let entry = missing.next() { submit(entry) }
      }
    }
  }
}

private struct DomainRow: View {
  let entry: DomainEntry
  let reading: DomainReading?
  let mail: Bool
  let registrationsLoaded: Bool
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    ViewThatFits(in: .horizontal) {
      if !type.isAccessibilitySize {
        HStack(spacing: 14) {
          name.frame(minWidth: 165, idealWidth: 165, maxWidth: .infinity, alignment: .leading)
          status.frame(width: 115, alignment: .leading)
          if mail {
            rules.frame(width: 160, alignment: .leading)
            catchAll.frame(width: 128, alignment: .leading)
          } else {
            count.frame(width: 110, alignment: .leading)
            provider.frame(width: 155, alignment: .leading)
            expires.frame(width: 165, alignment: .trailing)
          }
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        name
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
          status
          if mail { rules } else { count }
        }
        if mail {
          catchAll
        } else {
          layout {
            provider
            expires
          }
        }
      }
    }
    .padding(.vertical, 4)
    .font(.caption).monospacedDigit()
    .accessibilityElement(children: .combine)
  }
  private var name: some View {
    Text(entry.name).font(.headline).lineLimit(2).truncationMode(.middle)
  }
  @ViewBuilder private var status: some View {
    if mail {
      if let reading {
        ListStatus(text: reading.routing.label(l), color: reading.routing.color)
      } else {
        Text(l.t("读取中…", "Loading…")).foregroundStyle(.secondary)
      }
    } else if let site = entry.site {
      ListStatus(text: site.siteStatus(l), color: site.siteIsActive ? .green : .orange)
    } else {
      ListStatus(text: l.t("仅注册信息", "Registration only"), color: .secondary)
    }
  }
  private var count: some View {
    let value = reading?.records?.formatted() ?? (reading == nil ? "…" : "—")
    return Text(
      reading?.records == nil ? "DNS · " + value : l.t("DNS \(value) 条", "DNS · \(value)")
    ).foregroundStyle(.secondary)
  }
  private var registrationState: (String, Color)? {
    switch entry.registration?["status"].string {
    case "registration_pending": return (l.t("注册中", "Registration pending"), .orange)
    case "transfer_pending": return (l.t("转入中", "Transfer pending"), .orange)
    case "suspended": return (l.t("注册已暂停", "Registration suspended"), .red)
    case "expired": return (l.t("已过期", "Expired"), .red)
    case "redemption_period": return (l.t("赎回期", "Redemption period"), .red)
    case "pending_delete": return (l.t("待删除", "Pending deletion"), .red)
    default: return nil
    }
  }
  private var provider: some View {
    let unknown = registrationsLoaded
      ? l.t("第三方", "Third-party")
      : l.t("注册商未知", "Unknown registrar")
    let title =
      entry.registration != nil
      ? "Cloudflare"
      : reading?.registrar
        ?? (reading == nil ? "…" : unknown)
    return VStack(alignment: .leading, spacing: 2) {
      Text(title).foregroundStyle(.secondary).lineLimit(2).truncationMode(.tail)
      if let registrationState {
        ListStatus(text: registrationState.0, color: registrationState.1)
      }
    }
  }
  @ViewBuilder private var expires: some View {
    if let renewal = reading?.renewal {
      let date = renewal.date.formatted(.dateTime.year().month(.twoDigits).day().locale(l))
      let label = renewal.days <= 30 ? renewal.countdown(l) : l.t("到期", "Expires")
      Text(l.t(date + " " + label, label + " · " + date))
        .foregroundStyle(renewal.days <= 7 ? Color.red : renewal.days <= 30 ? .orange : .secondary)
    } else {
      Text(reading == nil ? "…" : "—").foregroundStyle(.secondary)
    }
  }
  @ViewBuilder private var rules: some View {
    if let rules = reading?.rules {
      Text(
        l.t(
          "规则 \(rules.total) 条 · 启用 \(rules.enabled)",
          "\(rules.total) rules · \(rules.enabled) enabled"))
    } else {
      Text(reading == nil ? "…" : l.t("规则数未知", "Rules unavailable")).foregroundStyle(.secondary)
    }
  }
  private var catchAll: some View {
    let label = reading?.catchAll.map { $0 ? l.t("开启", "On") : l.t("关闭", "Off") }
    return Text("Catch-all · " + (label ?? (reading == nil ? "…" : "—"))).foregroundStyle(
      .secondary)
  }
}
