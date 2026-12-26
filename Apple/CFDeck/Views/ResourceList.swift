import SwiftUI

struct ResourceList: View {
  let account: Account
  let endpoint: Endpoint
  @Environment(\.locale) private var l
  @Environment(\.horizontalSizeClass) private var width
  @State private var query = ""
  @State private var activity: WorkerActivity?
  @State private var activityError = ""
  @State private var refreshID = 0
  @State private var rows: [JSON] = []
  @State private var adding = false
  @State private var error = ""
  @State private var page = 0
  @State private var total: Int?
  @State private var shortcut: JSON?
  @State private var visitedProject: JSON?
  @State private var cursor: String?
  @State private var more = false
  @State private var busy = false
  private var kind: Resource { endpoint.kind }
  private var subtitle: String {
    switch kind {
    case .zones: return l.t("DNS、证书与路由", "DNS, certificates and routes")
    case .registrar: return l.t("到期时间与自动续费", "Expiration and auto-renewal")
    case .workers: return l.t("版本、触发器与分流", "Versions, triggers and traffic")
    case .pages: return l.t("构建、部署与环境变量", "Builds, deployments and variables")
    case .buckets: return l.t("文件、域名与存储策略", "Objects, domains and policies")
    case .gateways: return l.t("请求日志与模型路由", "Logs and model routing")
    default: return ""
    }
  }
  private var filtered: [JSON] {
    guard !query.isEmpty else { return rows }
    return rows.filter {
      let info = ResourcePresentation(kind: kind, row: $0, locale: l)
      return [kind.title($0), kind.subtitle($0), info.description, info.state?.0 ?? "", domainLinks($0).map(\.absoluteString).joined(separator: " ")]
        .contains { $0.localizedCaseInsensitiveContains(query) }
    }
  }
  private struct IdentifiedRow: Identifiable {
    let id: String
    let value: JSON
  }
  private var identified: [IdentifiedRow] {
    filtered.enumerated().map { index, row in
      let key = kind.identifier(row)
      return IdentifiedRow(id: key.isEmpty ? "index-\(index)" : "id-" + key, value: row)
    }
  }
  private var addTitle: String {
    switch kind {
    case .zones: return l.t("添加站点…", "Add site…")
    case .buckets: return l.t("创建存储桶…", "Create bucket…")
    case .workers: return l.t("创建 Worker…", "Create Worker…")
    case .pages: return l.t("创建项目…", "Create project…")
    case .bucketDomains, .workerDomains, .pageDomains, .gatewayDomains:
      return l.t("绑定域名…", "Connect domain…")
    case .workerRoutes, .routes: return l.t("添加路由…", "Add route…")
    case .gateways: return l.t("创建网关…", "Create gateway…")
    case .routeVersions: return l.t("创建版本…", "Create version…")
    case .aliases: return l.t("添加别名…", "Add alias…")
    case .secrets: return l.t("添加加密变量…", "Add secret…")
    default: return l.t("添加…", "Add…")
    }
  }
  @ViewBuilder private var addButton: some View {
    if kind.create != nil {
      WriteButton(api: endpoint.api, title: addTitle, resume: true) { adding = true }
        .disabled(busy)
    }
  }
  @ViewBuilder private var relatedAction: some View {
    if kind == .pageBuilds {
      NavigationLink(l.t("构建与部署设置", "Build & deployment settings")) {
        PagesBuildSettings(
          controls: PagesControls(
            api: endpoint.api, project: (endpoint.path as NSString).deletingLastPathComponent))
      }
    } else if kind == .versions {
      let store = WorkerVersions(endpoint: endpoint)
      NavigationLink(l.t("新版本与变量", "Versions & variables")) {
        WorkerVersionTools(store: store) { Task { await load() } }
      }
    } else if kind == .scripts {
      NavigationLink(l.t("管理 Workers", "Manage Workers")) {
        ResourceList(account: account, endpoint: Endpoint(.workers, api: endpoint.api))
      }
    }
  }
  private var quickLink: (String, String)? {
    switch kind {
    case .workers, .scripts: return (l.t("版本", "Versions"), "clock.arrow.circlepath")
    case .pages: return (l.t("部署", "Deployments"), "arrow.up.doc")
    case .buckets:
      return account.connections[.r2] != nil ? (l.t("文件", "Files"), "folder") : (l.t("存储策略", "Policies"), "list.bullet.rectangle")
    case .gateways: return (l.t("请求日志", "Logs"), "list.bullet.rectangle")
    default: return nil
    }
  }

  @ViewBuilder private func quickDestination(_ item: JSON) -> some View {
    if kind == .buckets {
      if account.connections[.r2] != nil { FilesLink(account: account, bucket: kind.identifier(item)) }
      else { BucketPolicy(api: endpoint.api, bucket: kind.identifier(item), accountID: account.accountID) }
    } else if let child = endpoint.shortcut(for: item) {
      ResourceList(account: account, endpoint: child)
        .onAppear { if kind == .pages { visitedProject = item } }
    } else {
      ContentUnavailableView(l.t("资源标识缺失，请刷新列表", "Missing resource ID. Refresh the list."),
        systemImage: "exclamationmark.triangle")
    }
  }

  private func domainLinks(_ item: JSON) -> [URL] {
    guard kind == .pages else { return [] }
    var seen = Set<String>()
    return item["domains"].items.compactMap { domain in
      let host = domain.string.lowercased()
      guard host != item["subdomain"].string.lowercased(), seen.insert(host).inserted,
        host.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)+$"#, options: .regularExpression) != nil
      else { return nil }
      return URL(string: "https://" + host)
    }
  }

  @ViewBuilder private func pageLinks(_ item: JSON) -> some View {
    let urls = domainLinks(item)
    if !urls.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        ForEach(urls, id: \.self) { url in
          Link(destination: url) {
            HStack(spacing: 4) {
              Text(url.host() ?? "").lineLimit(1).truncationMode(.middle)
              Image(systemName: "arrow.up.right").font(.caption2)
            }
          }.buttonStyle(.borderless).accessibilityHint(l.t("在浏览器中打开", "Open in browser"))
        }
      }.font(.callout)
    } else {
      Text(l.t("无自定义域名", "No custom domains")).font(.caption).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func rowLink(_ item: JSON) -> some View {
    NavigationLink {
      ResourceDetail(account: account, endpoint: endpoint, row: item) {
        visitedProject = nil
        if [.workers, .pages, .scripts].contains(kind) { query = "" }
        Task { await load() }
      }.onAppear { if kind == .pages { visitedProject = item } }
    } label: {
      ResourceListLabel(kind: kind, row: item, usage: activity?.byScript[item["name"].string],
        bucket: kind == .buckets ? endpoint : nil, refreshID: refreshID)
    }
    .accessibilityIdentifier(kind.title(item))
  }

  @ViewBuilder private func deletion(_ item: JSON) -> some View {
    let id = kind.identifier(item)
    if (kind.canDelete || kind == .versions) && !id.isEmpty && endpoint.api.allowWrites {
      let name = kind == .versions ? id : kind.title(item)
      ConfirmRowDeletion(name: name, resource: l.t(kind.label.0, kind.label.1)) { typed in
        if kind == .versions {
          try await WorkerVersions(endpoint: endpoint).delete(id: id, confirmation: typed)
        } else {
          var target = item
          // 列表可能只返回部分字段。先比对快照，再用详情执行原有的版本校验。
          if kind != .secrets {
            target = try await endpoint.api.json("GET", endpoint.itemPath(item))
            guard kind.identifier(target) == id, kind.title(target) == name else { throw DeckError.conflict }
            for key in ["id", "modified_at", "modified_on", "updated_at", "creation_date", "created_on"]
              where item[key] != .null && item[key] != target[key] { throw DeckError.conflict }
          }
          try await endpoint.remove(target, confirmation: typed)
        }
        rows.removeAll { kind.identifier($0) == id }
        await load()
      }.disabled(busy)
    }
  }

  private func quickButton(_ item: JSON, _ link: (String, String)) -> some View {
    Button(link.0, systemImage: link.1) { shortcut = item }
      .accessibilityIdentifier("shortcut-" + kind.identifier(item))
  }

  var body: some View {
    let matches = identified
    List {
      if !error.isEmpty {
        Section {
          Text(error).foregroundStyle(.red).font(.callout)
          Button(l.t("重试", "Retry")) { Task { await load() } }
        }
      }
      if kind.canDelete || kind.create != nil || kind.update != nil {
        ReadOnlyNotice(api: endpoint.api)
      }
      if (!rows.isEmpty || (kind == .versions && !error.isEmpty)) && query.isEmpty { relatedAction }
      let metrics = kind.listMetrics(rows, more: more, total: total, locale: l)
      if !rows.isEmpty && (metrics.count > 1 || !query.isEmpty || more || !activityError.isEmpty) {
        Section {
          if metrics.count > 1 { ListMetricStrip(metrics: metrics) }
        } footer: {
          if !activityError.isEmpty { Text(activityError) }
          if !query.isEmpty { Text(l.t("匹配 \(matches.count) 项", "\(matches.count) matches")) }
          if more { Text(l.t("分类统计仅含已载入的资源", "Counts by status cover loaded resources.")) }
        }
      }
      ForEach(matches) { entry in
        let item = entry.value
        let layout = width == .regular || kind != .pages
          ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
          HStack(spacing: 6) {
            rowLink(item)
            if width != .regular { deletion(item) }
          }
          if kind == .pages {
            pageLinks(item).frame(maxWidth: width == .regular ? 240 : .infinity, alignment: .leading)
          }
          if width == .regular, let quickLink {
            quickButton(item, quickLink).buttonStyle(.borderless).font(.callout).fixedSize()
          }
          if width == .regular { deletion(item) }
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .contextMenu {
          if let quickLink { quickButton(item, quickLink) }
          Button(l.t("复制名称", "Copy name"), systemImage: "doc.on.doc") {
            UIPasteboard.general.string = kind.title(item)
          }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
          if let quickLink { quickButton(item, quickLink).tint(.blue) }
        }
      }
      if busy {
        ProgressView().frame(maxWidth: .infinity)
      } else if more {
        Button(l.t("载入更多", "Load more")) { Task { await load(next: true) } }
      } else if matches.isEmpty && error.isEmpty && page > 0 {
        if query.isEmpty {
          EmptyResource(title: l.t("暂无资源", "No resources"), systemImage: "tray") {
            addButton
            relatedAction
          }
        } else {
          ContentUnavailableView.search(text: query)
        }
      }
    }
    .listSectionSpacing(.compact)
    .navigationTitle(l.t(kind.label.0, kind.label.1))
    .navigationDestination(item: $shortcut) { quickDestination($0) }
    .navigationSubtitle(subtitle)
    .searchable(text: $query, prompt: l.t("搜索已载入的资源", "Search loaded resources"))
    .refreshable { await load() }
    .task(id: refreshID) {
      guard kind == .workers, !rows.isEmpty else { return }
      do {
        let snapshot = try await WorkerActivity.read(api: endpoint.api, at: Date(), includeScripts: true)
        guard !Task.isCancelled else { return }
        activity = snapshot
        activityError = ""
      } catch {
        guard !Task.isCancelled else { return }
        activity = nil
        activityError = l.t("近 24 小时统计不可用 · ", "24-hour metrics unavailable · ") + error.localizedDescription
      }
    }
    .task {
      if page == 0 { await load() }
      else if let visitedProject { await refreshProject(visitedProject) }
    }
    .toolbar {
      Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
        .disabled(busy)
      addButton.accessibilityIdentifier("addResource")
    }
    .sheet(isPresented: $adding) {
      ResourceEditor(endpoint: endpoint, row: nil) { Task { await load() } }
    }
  }
  // 从部署记录返回时仅刷新该项目，不丢失已加载的其他页。
  private func refreshProject(_ row: JSON) async {
    guard !busy, kind == .pages else { return }
    busy = true
    defer { busy = false }
    do {
      let updated = try await endpoint.api.json("GET", endpoint.itemPath(row))
      guard !Task.isCancelled, let index = rows.firstIndex(of: row) else { return }
      guard kind.identifier(updated) == kind.identifier(row),
        row["id"] == .null || updated["id"] == row["id"] else { throw DeckError.conflict }
      rows[index] = updated
      error = ""
      visitedProject = nil
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
  }
  private func load(next: Bool = false) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    let number = next ? page + 1 : 1
    do {
      let value = try await endpoint.page(number, cursor: next ? cursor : nil)
      var seen = Set<String>()
      let result = (next ? rows + value.rows : value.rows).filter {
        let id = kind.identifier($0)
        return id.isEmpty || seen.insert(id).inserted
      }
      more =
        value.more && (!next || result.count > rows.count)
        && (!next || cursor == nil || cursor != value.cursor)
      total = value.total
      if !next { visitedProject = nil }
      rows = kind == .workers ? result.sorted {
        $0["observability"]["enabled"] == .bool(true) && $1["observability"]["enabled"] != .bool(true)
      } : result
      if !next { refreshID += 1 }
      cursor = value.cursor
      page = number
      error = ""
    } catch {
      if !next {
        rows = []
        page = 0
        more = false
        cursor = nil
      }
      self.error = error.localizedDescription
    }
  }
}

extension JSON {
  var zone: Zone {
    Zone(id: self["id"].string, name: self["name"].string, status: self.fields["status"]?.string)
  }
}

struct ResourceDetail: View {
  let account: Account
  let endpoint: Endpoint
  let row: JSON
  let changed: () -> Void
  var registration: JSON? = nil
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var edit = false
  @State private var saved = false
  @State private var scriptWorker: JSON?
  @State private var busy = false
  @State private var confirmation = ""
  @State private var error = ""
  @State private var pending: Operation?
  @State private var live: JSON?
  @State private var snapshot: JSON?
  @State private var status = ""
  private var api: API { endpoint.api }
  private var kind: Resource { endpoint.kind }
  private var item: JSON { live ?? row }
  private var title: String { kind.title(item) }
  private var id: String { kind.identifier(item) }
  private var path: String { endpoint.path + "/" + id.segment }
  private var parent: String { (endpoint.path as NSString).deletingLastPathComponent }
  private enum Operation: String, Identifiable {
    case remove, retry, rollback, deploy, check
    var id: String { rawValue }
    func title(_ l: Locale) -> String {
      switch self {
      case .remove: return l.t("删除", "Delete")
      case .retry: return l.t("重新构建", "Retry build")
      case .rollback: return l.t("回滚生产部署", "Roll back production")
      case .deploy: return l.t("部署此版本", "Deploy version")
      case .check: return l.t("重新验证域名", "Revalidate domain")
      }
    }
  }
  var body: some View {
    List {
      if busy { ProgressView() }
      if !error.isEmpty {
        Section {
          Text(error).foregroundStyle(.red)
          Button(l.t("刷新", "Refresh")) { Task { await inspect() } }
        }
      }
      if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
      if !id.isEmpty {
        if kind.canDelete || kind.update != nil
          || [.versions, .routeVersions, .scripts].contains(kind)
        {
          ReadOnlyNotice(api: api)
        }
        connections
        actions
      }
      facts
      if (kind.canDelete || kind == .versions) && !id.isEmpty && error.isEmpty {
        Section {
          WriteButton(api: api, title: l.t("删除…", "Delete…"), icon: "trash") {
            confirmation = ""
            pending = .remove
          }
        }
      }
    }
    .disabled(busy)
    .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if (kind.update != nil || scriptWorker != nil) && !id.isEmpty && error.isEmpty {
        WriteButton(api: api, title: l.t("编辑…", "Edit…"), icon: "pencil", resume: true) {
          edit = true
        }.disabled(busy).accessibilityIdentifier("editResource")
      }
    }
    .sheet(
      isPresented: $edit,
      onDismiss: {
        if saved {
          saved = false
          changed()
          dismiss()
        }
      }
    ) {
      ResourceEditor(
        endpoint: kind == .scripts ? Endpoint(.workers, api: api) : endpoint,
        row: scriptWorker ?? item
      ) { saved = true }
    }
    .alert(
      pending?.title(l) ?? "",
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { action in
      if action == .remove {
        TextField(title, text: $confirmation).textInputAutocapitalization(.never)
          .autocorrectionDisabled()
      }
      Button(action.title(l), role: action == .remove ? .destructive : nil) {
        Task { await apply(action) }
      }.disabled(action == .remove && confirmation != title)
      Button(l.t("取消", "Cancel"), role: .cancel) {}
    } message: { action in
      if action == .remove {
        Text(l.t("输入名称以确认删除\n", "Type the name to confirm deletion\n") + title)
      } else if action == .deploy && kind == .versions {
        Text(l.t("此版本将接收全部生产流量\n", "This version will receive all production traffic\n") + title)
      } else {
        Text(title)
      }
    }
    .task { await inspect() }
    .refreshable { await inspect() }
  }

  @ViewBuilder private var connections: some View {
    switch kind {
    case .zones:
      Section {
        NavigationLink(l.t("DNS 记录", "DNS records")) { DNSBrowser(api: api, zone: item.zone) }
        if let registration, let registrar = account.api(.registrar) {
          NavigationLink(l.t("域名注册与续费", "Registration & renewal")) {
            ResourceDetail(account: account, endpoint: Endpoint(.registrar, api: registrar),
              row: registration, changed: changed)
          }
        }
        NavigationLink("SSL/TLS") { SSLSettings(api: api, zone: item.zone) }
        NavigationLink(l.t("邮件路由", "Email routing")) {
          if let mail = account.api(.email) {
            EmailRouting(api: mail, accountID: account.accountID, zone: item.zone)
          } else {
            ConfigureAccount(account: account, feature: "Email Routing")
          }
        }
        NavigationLink(l.t("Worker 路由", "Worker routes")) {
          if let workers = account.api(.workers) {
            ResourceList(
              account: account, endpoint: Endpoint(.workerRoutes, api: workers, zoneID: id))
          } else {
            ConfigureAccount(account: account, feature: "Workers")
          }
        }
      }
    case .buckets:
      Section {
        NavigationLink(l.t("文件", "Files")) { FilesLink(account: account, bucket: id) }
        link(.bucketDomains)
        NavigationLink(l.t("CORS 与生命周期", "CORS & lifecycle")) {
          BucketPolicy(api: api, bucket: id, accountID: account.accountID)
        }.accessibilityIdentifier("bucketRules")
      }
      ManagedBucketDomain(api: api, bucket: id)
      UsageCard(api: api, metric: .bucket(id))
    case .scripts, .workers:
      let script =
        api.root + "/workers/scripts/"
        + (kind == .workers ? item["name"].string.segment : id.segment)
      Section {
        link(.versions, script)
        NavigationLink(l.t("新版本与变量", "Versions & variables")) {
          WorkerVersionTools(
            store: WorkerVersions(api: api, name: kind == .workers ? item["name"].string : id),
            changed: changed)
        }
        link(.deployments, script)
        link(.secrets, script)
        link(.workerDomains, kind == .workers ? item["name"].string : id)
      }
      if kind == .scripts || !item["name"].string.isEmpty {
        WorkerManagement(api: api, script: script)
      }
    case .pages:
      Section {
        link(.pageDomains)
        link(.pageBuilds)
      }
      PagesManagement(api: api, project: path, deployment: nil)
    case .pageBuilds:
      PagesManagement(api: api, project: parent, deployment: item)
    case .gateways:
      Section {
        link(.logs)
        link(.gatewayDomains)
        link(.routes)
        link(.aliases)
      }
      UsageCard(api: api, metric: .gateway(id))
    case .routes:
      Section {
        link(.routeVersions)
        link(.routeDeployments)
      }
    case .versions:
      Section(l.t("资源绑定", "Bindings")) {
        ForEach(item["resources"]["bindings"].items, id: \.self) { binding in
          LabeledContent(binding["name"].string, value: binding["type"].string)
        }
      }
    default: EmptyView()
    }
  }
  private func link(_ child: Resource, _ custom: String? = nil) -> some View {
    NavigationLink(l.t(child.label.0, child.label.1)) {
      ResourceList(account: account, endpoint: Endpoint(child, api: api, parent: custom ?? path))
    }
  }
  @ViewBuilder private var actions: some View {
    switch kind {
    case .versions, .routeVersions:
      WriteButton(api: api, title: Operation.deploy.title(l) + "…", icon: "arrow.up.doc") {
        pending = .deploy
      }.disabled(api.allowWrites && snapshot == nil)
    case .pageBuilds:
      WriteButton(api: api, title: Operation.retry.title(l) + "…", icon: "arrow.clockwise") {
        pending = .retry
      }
      if item["environment"].string == "production"
        && item["latest_stage"]["status"].string == "success"
      {
        WriteButton(
          api: api, title: Operation.rollback.title(l) + "…", icon: "arrow.uturn.backward"
        ) {
          pending = .rollback
        }.disabled(api.allowWrites && snapshot == nil)
      }
    case .pageDomains:
      WriteButton(api: api, title: Operation.check.title(l) + "…", icon: "checkmark") {
        pending = .check
      }
    default: EmptyView()
    }
  }
  private var keys: [String] {
    if kind == .logs {
      return [
        "id", "created_at", "provider", "model", "status_code", "cached", "duration", "tokens_in",
        "tokens_out", "cost", "success", "feedback", "score",
      ]
    }
    return [
      "name", "id", "version_id", "deployment_id", "domain_name", "status", "type", "zone_id",
      "name_servers",
      "original_name_servers", "paused", "auto_renew", "registry_expires_at", "expires_at",
      "domain", "hostname", "enabled", "minTLS", "location", "storage_class", "service",
      "environment", "pattern", "script", "production_branch", "subdomain", "domains", "url",
      "latest_stage", "strategy", "versions", "number", "cache_ttl", "cache_invalidate_on_update",
      "collect_logs", "authentication", "rate_limiting_interval", "rate_limiting_limit", "models",
      "elements", "logpush", "tags", "observability", "previews_enabled", "byok_only", "zdr",
      "compatibility_date", "main_module", "cname_target", "created_on", "created_at",
      "modified_on", "updated_at", "updated_on", "modified_at", "deployed_on",
    ]
  }
  private var facts: some View {
    Section(l.t("详情", "Details")) {
      ForEach(keys.filter { item[$0] != .null }, id: \.self) { key in
        let v = item[key].redacted
        VStack(alignment: .leading, spacing: 4) {
          let label = kind.fieldName(key)
          Text(l.t(label.0, label.1)).font(.caption).foregroundStyle(.secondary)
          Text(display(v, key: key)).font(.callout.monospaced()).textSelection(.enabled)
        }
      }
    }
  }
  private func display(_ value: JSON, key: String) -> String {
    if case .bool(let flag) = value { return flag ? l.t("是", "Yes") : l.t("否", "No") }
    if case .array(let items) = value, items.allSatisfy({ !$0.string.isEmpty }) {
      return items.isEmpty ? l.t("无", "None") : items.map(\.string).joined(separator: ", ")
    }
    if key == "subdomain", case .bool(let enabled) = value["enabled"] {
      let address = value.first("url", "name")
      return enabled ? (address.isEmpty ? l.t("已启用", "Enabled") : address) : l.t("已关闭", "Disabled")
    }
    if key == "observability", case .bool(let enabled) = value["enabled"] {
      return enabled ? l.t("已启用", "Enabled") : l.t("已关闭", "Disabled")
    }
    if key == "latest_stage", !value["status"].string.isEmpty {
      return value["name"].string + " · " + display(value["status"], key: "status")
    }
    if ["environment", "status"].contains(key) {
      switch value.string {
      case "production": return l.t("生产", "Production")
      case "preview": return l.t("预览", "Preview")
      case "active": return l.t("已生效", "Active")
      case "pending": return l.t("待处理", "Pending")
      case "success": return l.t("成功", "Success")
      case "failure": return l.t("失败", "Failed")
      default: break
      }
    }
    if ["created_on", "created_at", "modified_on", "updated_on", "updated_at", "modified_at", "deployed_on", "expires_at", "registry_expires_at"].contains(key) { return listDate(value.string, locale: l) }
    return value.display
  }
  private func revision() async throws -> JSON {
    if kind == .pageBuilds {
      return try await api.json("GET", parent)["canonical_deployment"]["id"]
    }
    let history = try await api.json("GET", parent + "/deployments")
    if case .array = history { return history }
    guard case .array = history["deployments"] else { throw DeckError.unexpected }
    return history["deployments"]
  }
  private func inspect() async {
    guard !busy, !id.isEmpty else { return }
    busy = true
    defer { busy = false }
    error = ""
    snapshot = nil
    do {
      if kind == .scripts {
        scriptWorker = nil
        let worker = try await api.json("GET", api.root + "/workers/workers/" + id.segment)
        guard worker["name"].string == id, !worker["id"].string.isEmpty else {
          throw DeckError.conflict
        }
        scriptWorker = worker
      } else if ![.deployments, .routeDeployments, .secrets].contains(kind) {
        let result = try await api.json("GET", endpoint.itemPath(row))
        guard kind.identifier(result) == kind.identifier(row) else { throw DeckError.conflict }
        if kind == .logs {
          var summary: JSON = [:]
          for key in keys where result[key] != .null { summary[key] = result[key] }
          live = summary
        } else {
          live = result
        }
      }
      if [.versions, .routeVersions, .pageBuilds].contains(kind) {
        let prior = try await revision()
        if prior != .null { snapshot = prior }
      }
    } catch { self.error = error.localizedDescription }
  }
  private func apply(_ operation: Operation) async {
    guard api.allowWrites, !busy, !id.isEmpty else { return }
    busy = true
    defer { busy = false }
    do {
      let target = try endpoint.itemPath(item)
      if operation != .remove { try await endpoint.verifyRevision(item) }
      switch operation {
      case .remove:
        if kind == .versions {
          try await WorkerVersions(endpoint: endpoint).delete(id: id, confirmation: confirmation)
        } else {
          try await endpoint.remove(item, confirmation: confirmation)
        }
      case .check:
        _ = try await api.request("PATCH", target)
      case .retry:
        _ = try await api.request("POST", target + "/retry")
      case .rollback, .deploy:
        guard let prior = snapshot, try await revision() == prior else { throw DeckError.conflict }
        if operation == .rollback {
          _ = try await api.request("POST", target + "/rollback")
        } else {
          let body: JSON =
            kind == .versions
            ? [
              "strategy": "percentage",
              "versions": [["version_id": .string(id), "percentage": .number(100)]],
            ]
            : ["version_id": .string(id)]
          _ = try await api.json("POST", parent + "/deployments", body: body)
          status = l.t("部署已提交，请查看部署历史", "Deployment submitted. Check deployment history.")
          snapshot = nil
          do { snapshot = try await revision() } catch { self.error = error.localizedDescription }
          return
        }
      }
      changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
