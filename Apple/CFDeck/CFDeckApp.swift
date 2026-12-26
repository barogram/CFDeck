import SwiftUI

@main
struct CFDeckApp: App {
  @State private var session = Session()
  @AppStorage("language") private var language = "zh-Hans"
  @State private var navigation = NavigationState.shared
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      RootView(tab: $navigation.tab)
        .environment(session)
        .environment(\.locale, Locale(identifier: language))
        .tint(.orange)
        .task {
          guard !session.loaded else { return }
          #if targetEnvironment(macCatalyst)
            if !session.testing { await session.updates.install(atLaunch: true) }
          #endif
          session.restore()
          if session.loaded && !session.testing && session.updates.error == nil {
            await session.updates.check(proxy: session.updateProxy, automatic: true)
          }
        }
        .overlay {
          if phase == .background { Color(uiColor: .systemBackground).ignoresSafeArea() }
        }
    }
    .onChange(of: phase) {
      if phase == .active && session.loaded && !session.testing {
        Task { await session.updates.check(proxy: session.updateProxy, automatic: true) }
      }
      if phase == .background { Task { await RequestSessions.shared.clear() } }
    }
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button(language == "en" ? "Settings…" : "设置…") { navigation.tab = .settings }
          .keyboardShortcut(",", modifiers: .command).disabled(session.active == nil)
      }
      CommandGroup(after: .toolbar) {
        Button(language == "en" ? "Search DNS" : "搜索 DNS") { navigation.tab = .tool(.dns) }
          .keyboardShortcut("k", modifiers: .command).disabled(session.active == nil)
      }
    }
  }
}

private struct RootView: View {
  @AppStorage("showCloudTokens") private var showCloudTokens = false
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @Binding var tab: AppRoute
  var body: some View {
    if let error = session.loadError {
      ContentUnavailableView {
        Label(
          l.t("无法载入账户", "Cannot load accounts"),
          systemImage: "person.crop.circle.badge.exclamationmark")
      } description: {
        Text(error)
      } actions: {
        Button(l.t("重试", "Retry")) { session.restore() }
        Button(l.t("仅使用已保存的账户", "Use saved accounts only")) { session.restore(skipSeed: true) }
      }
    } else if !session.loaded {
      ProgressView()
    } else if let account = session.active {
      #if targetEnvironment(macCatalyst)
        MacWorkspace(account: account, tab: $tab, showCloudTokens: showCloudTokens)
          .onChange(of: account.id) { _, _ in tab = .overview }
      #else
        TabView(selection: $tab) {
          Tab(l.t("概览", "Overview"), systemImage: "square.grid.2x2.fill", value: AppRoute.overview)
          {
            NavigationStack { Overview(account: account) }.id(session.revision)
          }
          Tab(l.t("服务", "Services"), systemImage: "cloud.fill", value: AppRoute.services) {
            NavigationStack { Services(account: account) }.id(session.revision).id(showCloudTokens)
          }
          Tab(
            l.t("DNS 搜索", "DNS search"), systemImage: "magnifyingglass", value: AppRoute.tool(.dns),
            role: .search
          ) {
            NavigationStack { Tool.dns.destination(account) }.id(session.revision)
          }
          Tab(l.t("设置", "Settings"), systemImage: "gearshape.fill", value: AppRoute.settings) {
            NavigationStack { Settings() }
          }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: account.id) { _, _ in tab = .overview }
      #endif
    } else {
      Welcome().onAppear { tab = .overview }
    }
  }
}

struct ConfigureAccount: View {
  let account: Account
  var feature = "Cloudflare"
  @Environment(\.locale) private var l
  @State private var edit = false
  var body: some View {
    ContentUnavailableView {
      Label(l.t("尚未配置 ", "Set up ") + feature, systemImage: "key")
    } actions: {
      Button(l.t("配置账户…", "Configure account…")) { edit = true }
        .buttonStyle(.glassProminent)
    }
    .sheet(isPresented: $edit) { AccountEditor(account: account) { edit = false } }
  }
}

enum Tool: Hashable, Identifiable {
  case resource(Resource)
  case dns, mail, redirects, access, tunnel, ai, objects, tokens
  case integration(Integration)
  var id: Self { self }
  var service: Product? {
    switch self {
    case .resource(let kind): return kind.service
    case .dns: return .domains
    case .mail: return .email
    case .redirects: return .redirects
    case .access: return .access
    case .tunnel: return .tunnel
    case .ai: return .inference
    default: return nil
    }
  }
  func title(_ l: Locale) -> String {
    switch self {
    case .resource(.zones): return l.t("域名与站点", "Domains & sites")
    case .resource(let kind): return l.t(kind.label.0, kind.label.1)
    case .dns: return l.t("DNS 记录", "DNS records")
    case .mail: return l.t("邮件路由", "Email Routing")
    case .redirects: return l.t("批量重定向", "Bulk Redirects")
    case .access: return "Access"
    case .tunnel: return "Tunnel"
    case .ai: return "Workers AI"
    case .tokens: return l.t("API 令牌管理", "API token management")
    case .objects: return l.t("R2 文件", "R2 files")
    case .integration(let kind): return kind.rawValue
    }
  }
  var icon: String {
    switch self {
    case .resource(.zones): return "globe"
    case .resource(.registrar): return "calendar"
    case .resource(.buckets): return "externaldrive.fill"
    case .resource(.workers): return "bolt.fill"
    case .resource(.scripts): return "chevron.left.forwardslash.chevron.right"
    case .resource(.workerDomains): return "link"
    case .resource(.pages): return "doc.richtext.fill"
    case .resource(.gateways): return "cpu"
    case .dns: return "point.3.connected.trianglepath.dotted"
    case .mail: return "envelope.fill"
    case .redirects: return "arrow.turn.up.right"
    case .access: return "shield.lefthalf.filled"
    case .tunnel: return "network"
    case .ai: return "waveform"
    case .tokens: return "key.horizontal.fill"
    case .objects: return "folder.fill"
    default: return "link.circle.fill"
    }
  }
  var color: Color {
    switch service {
    case .domains, .registrar, .redirects: return .orange
    case .tunnel, .access: return .teal
    case .gateway, .inference: return .purple
    case .workers, .pages: return .indigo
    default: return .blue
    }
  }
  @ViewBuilder func destination(_ account: Account) -> some View {
    if self == .tokens {
      TokenManager(account: account)
    } else if case .integration(let kind) = self {
      if let api = account.integration(kind) {
        IntegrationBrowser(
          api: api, kind: kind.rawValue.lowercased(), resource: api.connection?.resource ?? "")
      } else {
        ConfigureAccount(account: account, feature: kind.rawValue)
      }
    } else if self == .objects {
      if let c = account.connections[.r2], !c.resource.isEmpty {
        FilesLink(account: account, bucket: c.resource)
      } else {
        ConfigureAccount(account: account, feature: "R2 S3")
      }
    } else if self == .resource(.zones) || self == .resource(.registrar) {
      if account.api(.domains) != nil || account.api(.registrar) != nil {
        DomainDirectory(account: account, registeredOnly: self == .resource(.registrar))
      } else {
        ConfigureAccount(account: account, feature: Product.domains.rawValue)
      }
    } else if let service, let api = account.api(service) {
      switch self {
      case .resource(let kind): ResourceList(account: account, endpoint: Endpoint(kind, api: api))
      case .dns: DNSBrowser(api: api, zone: nil)
      case .mail: DomainDirectory(account: account, mail: true)
      case .tunnel: TunnelBrowser(api: api, accountID: account.accountID)
      case .redirects: BulkRedirects(api: api, accountID: account.accountID)
      case .access: AccessBrowser(api: api, accountID: account.accountID)
      case .ai: WorkersAILab(api: api)
      default: EmptyView()
      }
    } else {
      ConfigureAccount(account: account, feature: service?.rawValue ?? "Cloudflare")
    }
  }
}

struct FilesLink: View {
  let account: Account
  let bucket: String
  var body: some View {
    if let c = account.connections[.r2] {
      ObjectBrowser(
        credentials: ObjectCredentials(
          accountID: account.accountID, accessKey: c.accessKey, secretKey: c.secret,
          publicOrigin: c.resource == bucket ? c.origin : "", allowWrites: c.writes,
          proxy: account.effectiveProxy, permission: account.writeAccess[.connection(.r2)]), bucket: bucket)
    } else {
      ConfigureAccount(account: account, feature: "R2 S3")
    }
  }
}

private extension Tool {
  func summary(_ l: Locale) -> String {
    switch self {
    case .resource(.zones): return l.t("查找域名、查看证书与到期日", "Domain lookup, certificates and expiry")
    case .dns: return l.t("跨域名搜索、修改解析和代理状态", "Search across domains and edit proxy settings")
    case .mail: return l.t("转发规则、收件地址与 Catch-all", "Forwarding rules, destinations and catch-all")
    case .redirects: return l.t("管理来源网址与跳转目标", "Manage source and destination URLs")
    case .tunnel: return l.t("检查隧道连接与公网主机名", "Tunnel health and public hostnames")
    case .access: return l.t("应用、访问策略与服务令牌", "Applications, policies and service tokens")
    case .resource(.buckets): return l.t("绑定域名、设置 CORS 和生命周期", "Custom domains, CORS and lifecycle rules")
    case .objects, .integration(.r2): return l.t("浏览目录、上传文件和复制链接", "Browse folders, upload files and copy links")
    case .resource(.workers): return l.t("管理版本、触发器与流量分配", "Versions, triggers and traffic splits")
    case .resource(.scripts): return l.t("按脚本查看部署、变量与密钥", "Deployments, variables and secrets by script")
    case .resource(.workerDomains): return l.t("将域名绑定到 Worker", "Connect a hostname to a Worker")
    case .resource(.pages): return l.t("查看构建、重试部署与回滚", "Inspect builds, retry deployments and roll back")
    case .resource(.gateways): return l.t("查看请求日志、配置模型路由", "Request logs and model routing")
    case .ai: return l.t("查看用量、调试模型", "Check usage and try models")
    case .tokens: return l.t("管理令牌权限和资源范围", "Manage permissions and resource scopes")
    case .integration(.tailscale): return l.t("查看 Tailnet 设备与内网地址", "Tailnet devices and private IPs")
    case .integration(.headscale): return l.t("查看自建网络中的设备", "Devices on your self-hosted network")
    case .integration(.pangolin): return l.t("站点、域名与内外网资源", "Sites, domains and private or public resources")
    case .integration(.resend): return l.t("邮件、发信额度与请求日志", "Emails, sending limits and request logs")
    case .resource: return ""
    }
  }
}

struct Services: View {
  @AppStorage("showCloudTokens") private var showCloudTokens = false
  let account: Account
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var textSize
  @State private var query = ""

  private var groups: [(String, [Tool])] {
    var sections: [(String, [Tool])] = [
      (l.t("站点与邮件", "Sites & email"), [.resource(.zones), .dns, .mail, .redirects]),
      (l.t("私有网络", "Private network"), [.tunnel, .access]),
      (l.t("存储", "Storage"), [.resource(.buckets), .objects]),
      (l.t("计算", "Compute"),
        [.resource(.workers), .resource(.scripts), .resource(.workerDomains), .resource(.pages)]),
      ("AI", [.resource(.gateways), .ai])
    ]
    if showCloudTokens { sections.append((l.t("访问管理", "Access management"), [.tokens])) }
    sections.append((l.t("独立集成", "Integrations"),
      Integration.allCases.filter { $0 != .r2 }.map(Tool.integration)))
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return sections }
    return sections.compactMap { name, tools in
      let matches = tools.filter { tool in
        let aliases = tool == .resource(.zones) ? "域名注册 查询 续费 Registrar registration lookup renewal" : ""
        return [name, tool.title(l), tool.summary(l), tool.service?.rawValue ?? "", aliases]
          .contains { $0.localizedCaseInsensitiveContains(term) }
      }
      return matches.isEmpty ? nil : (name, matches)
    }
  }

  var body: some View {
    let results = groups
    GeometryReader { proxy in
      let columns = proxy.size.width >= 680 && !textSize.isAccessibilitySize ? 2 : 1
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          ForEach(results, id: \.0) { name, tools in
            VStack(alignment: .leading, spacing: 9) {
              Text(name).font(.headline).accessibilityAddTraits(.isHeader)
              Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(Array(stride(from: 0, to: tools.count, by: columns)), id: \.self) { start in
                  GridRow {
                    ForEach(tools[start..<min(start + columns, tools.count)]) { tool in
                      serviceLink(tool)
                    }
                    if columns == 2 && start + 1 == tools.count {
                      Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                  }
                }
              }
            }
          }
        }
        .frame(maxWidth: 1120, alignment: .leading)
        .padding()
        .frame(maxWidth: .infinity)
      }
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .overlay { if results.isEmpty { ContentUnavailableView.search(text: query) } }
    .navigationTitle(l.t("服务", "Services")).searchable(text: $query)
  }

  private func serviceLink(_ tool: Tool) -> some View {
    NavigationLink {
      tool.destination(account)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: tool.icon).font(.title3)
          .foregroundStyle(tool.color).frame(width: 40, height: 40)
          .background(tool.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 4) {
          Text(tool.title(l)).font(.body.weight(.semibold))
          Text(tool.summary(l)).font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
      }
      .padding(14)
      .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tool.title(l))
    .accessibilityHint(tool.summary(l))
  }
}
