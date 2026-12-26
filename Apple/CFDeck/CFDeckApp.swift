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
    .sheet(isPresented: $edit) { AccountEditor(account: account) }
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

struct Services: View {
  @AppStorage("showCloudTokens") private var showCloudTokens = false
  let account: Account
  @Environment(\.locale) private var l
  @State private var query = ""
  var body: some View {
    List {
      group(
        l.t("站点与邮件", "Sites & email"),
        [.resource(.zones), .dns, .mail, .redirects])
      group(l.t("私有网络", "Private network"), [.tunnel, .access])
      group(l.t("存储", "Storage"), [.resource(.buckets), .objects])
      group(
        l.t("计算", "Compute"),
        [.resource(.workers), .resource(.scripts), .resource(.workerDomains), .resource(.pages)])
      group("AI", [.resource(.gateways), .ai])
      if showCloudTokens { group(l.t("访问管理", "Access management"), [.tokens]) }
      group(
        l.t("独立集成", "Integrations"), Integration.allCases.filter { $0 != .r2 }.map(Tool.integration)
      )
    }
    .navigationTitle(l.t("服务", "Services")).searchable(text: $query)
  }
  @ViewBuilder func group(_ name: String, _ tools: [Tool]) -> some View {
    let matches = tools.filter {
      query.isEmpty || $0.title(l).localizedCaseInsensitiveContains(query)
        || ($0.service?.rawValue.localizedCaseInsensitiveContains(query) ?? false)
        || ($0 == .resource(.zones) && l.t("域名注册 查询 续费", "Registrar registration lookup renewal").localizedCaseInsensitiveContains(query))
        || name.localizedCaseInsensitiveContains(query)
    }
    if !matches.isEmpty {
      Section(name) {
        ForEach(matches) { tool in
          NavigationLink {
            tool.destination(account)
          } label: {
            Label {
              Text(tool.title(l))
            } icon: {
              Image(systemName: tool.icon).foregroundStyle(tool.color)
            }
          }
        }
      }
    }
  }
}
