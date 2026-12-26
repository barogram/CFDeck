import SwiftUI
import UniformTypeIdentifiers

extension Locale {
  func t(_ zh: String, _ en: String) -> String {
    language.languageCode?.identifier == "en" ? en : zh
  }
}

@Observable @MainActor final class Session {
  private(set) var revision = UUID()
  private(set) var workspace = Workspace() {
    didSet {
      let account = workspace.active
      if account?.withoutWriteFlags == oldValue.active?.withoutWriteFlags {
        for (target, value) in account?.writeFlags ?? [:] { grants[target]?.set(value) }
      } else {
        for access in grants.values { access.set(false) }
        grants.removeAll()
        if let account {
          for (target, value) in account.writeFlags {
            grants[target] = WriteAccess(owner: account.id, target: target, enabled: value)
          }
        }
        revision = UUID()
      }
    }
  }
  var loadError: String?
  var loaded = false
  private var grants: [WriteTarget: WriteAccess] = [:]
  var active: Account? {
    var account = workspace.active
    account?.writeAccess = grants
    return account
  }

  func permit(_ permission: WriteAccess) throws {
    guard var account = workspace.active, account.id == permission.owner,
      grants[permission.target] === permission
    else { throw DeckError.conflict }
    try account.setWrites(true, for: permission.target)
    try save(account)
  }
  let updates = UpdateManager()
  var updateProxy: String {
    workspace.appProxy?.enabled == true ? workspace.appProxy?.address ?? "" : ""
  }
  var testing: Bool {
    #if DEBUG
      return ProcessInfo.processInfo.arguments.contains("-UITesting")
    #else
      return false
    #endif
  }

  func restore(skipSeed: Bool = false) {
    do {
      let store = try LocalStore.standard(testing)
      #if DEBUG
        if testing && ProcessInfo.processInfo.arguments.contains("-EmptyWorkspace") {
          if ProcessInfo.processInfo.arguments.contains("-SeedTestConnection") {
            let seed = Seed(
              accountID: String(repeating: "a", count: 32), token: "local-fixture",
              allowWrites: !ProcessInfo.processInfo.arguments.contains("-ReadOnlyFixture"))
            _ = try store.applying(seed, to: Workspace())
          } else {
            try store.save(Workspace())
          }
        }
      #endif
      workspace = try store.load()
      if !testing && !skipSeed,
        let seed = try store.seed(
          environment: ProcessInfo.processInfo.environment, external: LocalStore.externalConfig())
      {
        workspace = try store.applying(seed, to: workspace)
      }
      loadError = nil
      loaded = true
    } catch { loadError = error.localizedDescription }
  }

  func importFile(_ url: URL) throws {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let store = try LocalStore.standard(testing)
    workspace = try store.applying(store.importSeed(url), to: workspace, explicit: true)
  }

  func persist(_ change: (inout Workspace) -> Void) throws {
    var next = workspace
    change(&next)
    try LocalStore.standard(testing).save(next)
    workspace = next
  }

  func save(_ draft: Account) throws {
    var account = draft
    account.applicationProxy = nil
    account.writeAccess = [:]
    try account.validate()
    try persist { state in
      if let i = state.accounts.firstIndex(where: { $0.id == account.id }) {
        state.accounts[i] = account
      } else {
        state.accounts.append(account)
      }
      state.selected = account.id
    }
  }
}

struct LanguageMenu: View {
  @AppStorage("language") var language = "zh-Hans"
  var body: some View {
    Menu {
      Picker("Language", selection: $language) {
        Text("简体中文").tag("zh-Hans")
        Text("English").tag("en")
      }
    } label: {
      Label(language == "en" ? "Language" : "语言", systemImage: "globe")
    }
    .accessibilityIdentifier("languageMenu")
  }
}

struct Welcome: View {
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @State private var account = ""
  @State private var key = ""
  @State private var writes = false
  @State private var message = ""
  @State private var checking = false
  @State private var more = false
  @State private var proxyEditor = false
  @State private var syncing = false
  @State private var importing = false
  @State private var updating = false
  @FocusState private var focus: Int?
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          VStack(alignment: .leading, spacing: 10) {
            Image("Mark").resizable().scaledToFit().frame(width: 72, height: 72)
              .clipShape(.rect(cornerRadius: 18)).padding(.bottom, 8)
            Text("CFDeck").font(.largeTitle.bold())
            Text(l.t("连接 Cloudflare 账户", "Connect your Cloudflare account"))
              .font(.title3.weight(.medium)).foregroundStyle(.secondary)
          }
          VStack(alignment: .leading, spacing: 14) {
            TextField(l.t("账户 ID", "Account ID"), text: $account)
              .focused($focus, equals: 1).submitLabel(.next).onSubmit { focus = 2 }
              .accessibilityIdentifier("accountID")
            Divider()
            SecureField("API Token", text: $key).focused($focus, equals: 2)
              .accessibilityIdentifier("apiToken")
            Divider()
            Toggle(l.t("允许修改资源", "Allow resource changes"), isOn: $writes)
          }
          .padding(20).background(.background, in: .rect(cornerRadius: 24))
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          if !message.isEmpty { Text(message).foregroundStyle(.red).font(.callout) }
          Button {
            focus = nil
            Task { await connect() }
          } label: {
            HStack {
              if checking { ProgressView() }
              Text(l.t("连接账户", "Connect")).fontWeight(.semibold)
            }.frame(maxWidth: .infinity).padding(.vertical, 5)
          }
          .buttonStyle(.glassProminent).controlSize(.large)
          .disabled(account.trimmed.isEmpty || key.trimmed.isEmpty || checking)
          .accessibilityIdentifier("connect")
          HStack {
            Link(
              l.t("创建 API Token", "Create API token"),
              destination: URL(string: "https://dash.cloudflare.com/profile/api-tokens")!)
            Spacer()
            Menu(l.t("更多选项…", "More options…")) {
              Button(l.t("配置同步…", "Sync settings…")) { syncing = true }
              Button(l.t("应用代理…", "App proxy…")) { proxyEditor = true }
              Button(l.t("软件更新…", "Software Update…")) { updating = true }
              Button(l.t("手动配置…", "Configure manually…")) { more = true }
              Button(l.t("导入配置…", "Import configuration…")) { importing = true }
            }.accessibilityIdentifier("moreOptions")
          }.font(.callout)
        }
        .frame(maxWidth: 480).padding(.horizontal, 24).padding(.top, 32)
        .frame(maxWidth: .infinity)
      }
      .background {
        ZStack {
          Color(uiColor: .systemGroupedBackground)
          RadialGradient(
            colors: [.orange.opacity(0.25), .clear], center: .topTrailing, startRadius: 10,
            endRadius: 390)
          RadialGradient(
            colors: [.indigo.opacity(0.15), .clear], center: .bottomLeading, startRadius: 0,
            endRadius: 320)
        }.ignoresSafeArea()
      }
      .toolbar { ToolbarItem(placement: .topBarTrailing) { LanguageMenu() } }
      .scrollDismissesKeyboard(.interactively)
      .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
        do { try session.importFile(result.get()) } catch { message = error.localizedDescription }
      }
      .sheet(isPresented: $syncing) { SyncSettings(profile: session.workspace.syncProfile) }
      .sheet(isPresented: $proxyEditor) { ProxyEditor(value: session.workspace.appProxy) }
      .sheet(isPresented: $updating) {
        NavigationStack {
          Form { UpdateSettings() }
            .toolbar { Button(l.t("完成", "Done")) { updating = false } }
        }
      }
      .sheet(isPresented: $more) {
        AccountEditor(
          account: Account(
            label: "Cloudflare", accountID: account.trimmed,
            tokens: key.isEmpty ? [] : [Token(secret: key.trimmed, writes: writes)])) { more = false }
      }
    }
  }
  private func connect() async {
    let draft = Account(
      label: "Cloudflare", accountID: account.trimmed.lowercased(),
      tokens: [Token(secret: key.trimmed, writes: writes)])
    checking = true
    defer { checking = false }
    do {
      try draft.validate()
      guard let api = session.workspace.routed(draft).api(.domains) else { throw DeckError.denied }
      try await api.verify()
      try session.save(draft)
    } catch { message = error.localizedDescription }
  }
}

struct Settings: View {
  @AppStorage("showCloudTokens") private var showCloudTokens = false
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @AppStorage("language") var language = "zh-Hans"
  @State private var importing = false
  @State private var editor: Account?
  @State private var removing: Account?
  @State private var proxyEditor = false
  @State private var syncing = false
  @State private var message = ""
  var body: some View {
    Form {
      Section(l.t("账户", "Accounts") + " · " + session.workspace.accounts.count.formatted()) {
        ForEach(session.workspace.accounts) { account in
          Button {
            editor = account
          } label: {
            HStack {
              VStack(alignment: .leading) {
                Text(account.label).foregroundStyle(.primary)
                Text(l.t("\(account.tokens.count) 个令牌 · \(account.connections.count) 项集成",
                  "\(account.tokens.count) tokens · \(account.connections.count) integrations"))
                  .font(.caption).foregroundStyle(.secondary)
                Text(account.accountID).font(.caption.monospaced()).lineLimit(1).truncationMode(
                  .middle
                ).foregroundStyle(.secondary)
              }
              Spacer()
              if account.id == session.active?.id {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
              }
              Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
          }.buttonStyle(.plain)
            .swipeActions {
              Button(l.t("移除", "Remove"), role: .destructive) { removing = account }
            }
            .contextMenu {
              Button(l.t("切换账户", "Switch account")) {
                do { try session.persist { $0.selected = account.id } } catch {
                  message = error.localizedDescription
                }
              }
              Button(l.t("移除…", "Remove…"), role: .destructive) { removing = account }
            }
        }
        Button(l.t("添加账户…", "Add account…"), systemImage: "plus") { editor = Account() }
        Button(l.t("导入配置…", "Import configuration…"), systemImage: "square.and.arrow.down") {
          importing = true
        }
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
      }
      Section(l.t("本机设置", "On this device")) {
        Button {
          syncing = true
        } label: {
          HStack {
            Label(l.t("配置同步", "Account sync"), systemImage: "arrow.triangle.2.circlepath.icloud")
              .foregroundStyle(.primary, .orange)
            Spacer()
            Text(session.workspace.syncProfile?.enabled == true ? l.t("手动", "Manual") : l.t("仅本机", "Local only"))
              .foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
          }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("accountSync")
        .sheet(isPresented: $syncing) { SyncSettings(profile: session.workspace.syncProfile) }
        Button {
          proxyEditor = true
        } label: {
          HStack {
            Label(l.t("应用代理", "App proxy"), systemImage: "network").foregroundStyle(.primary, .orange)
            Spacer()
            if let proxy = session.workspace.appProxy, proxy.enabled {
              Text(proxy.kind.rawValue).foregroundStyle(.secondary)
            } else {
              Text(l.t("关闭", "Off")).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
          }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("appProxy")
      }
      Section {
        Toggle(l.t("显示 API 令牌管理", "Show API token management"), isOn: $showCloudTokens)
          .accessibilityIdentifier("showCloudTokens")
        if showCloudTokens, let account = session.active {
          NavigationLink(l.t("API 令牌管理", "API token management")) {
            TokenManager(account: account).id(session.revision)
          }.accessibilityIdentifier("cloudTokens")
        }
      } footer: {
        Text(
          l.t(
            "管理 Cloudflare 上的令牌。关闭后仅隐藏入口。",
            "Manage tokens on Cloudflare. Turning this off only hides the feature."))
      }
      Section {
        Picker(l.t("界面语言", "Language"), selection: $language) {
          Text("简体中文").tag("zh-Hans")
          Text("English").tag("en")
        }
        Link(
          l.t("权限指南", "Token permissions"),
          destination: URL(
            string: "https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md")!)
      }
      UpdateSettings()
    }
    .navigationTitle(l.t("设置", "Settings"))
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      do { try session.importFile(result.get()) } catch { message = error.localizedDescription }
    }
    .sheet(isPresented: $proxyEditor) { ProxyEditor(value: session.workspace.appProxy) }
    .sheet(item: $editor) { AccountEditor(account: $0) { editor = nil } }
    .alert(
      l.t("从本机移除账户？", "Remove account from this device?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { account in
      Button(l.t("移除", "Remove"), role: .destructive) {
        do {
          try session.persist {
            $0.accounts.removeAll { $0.id == account.id }
            if $0.selected == account.id { $0.selected = $0.accounts.first?.id }
          }
        } catch { message = error.localizedDescription }
      }
      Button(l.t("取消", "Cancel"), role: .cancel) {}
    } message: {
      Text($0.label)
    }
  }
}

// 由展示表单的父视图关闭对应弹窗，避免嵌套导航时关闭错误层级。
struct AccountEditor: View {
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @State var account: Account
  let close: () -> Void
  @State private var original: Account?
  @State private var initialized = false
  @State private var token: Token?
  @State private var integration: Integration?
  @State private var error = ""
  @State private var checks = [UUID: String]()
  @State private var busy = false
  private func localState(_ enabled: Bool) -> some View {
    Label(
      enabled ? l.t("本机可写", "Writes enabled") : l.t("本机只读", "Read-only here"),
      systemImage: enabled ? "pencil" : "lock"
    )
    .font(.caption).foregroundStyle(.secondary)
  }
  private var existing: Bool { session.workspace.accounts.contains { $0.id == account.id } }
  var body: some View {
    NavigationStack {
      Form {
        Section("Cloudflare") {
          TextField(l.t("账户名称", "Account name"), text: $account.label).accessibilityIdentifier(
            "accountName")
          TextField(l.t("账户 ID", "Account ID"), text: $account.accountID)
            .font(.callout.monospaced()).disabled(existing).accessibilityIdentifier("accountID")
        }
        Section {
          ForEach(account.tokens) { entry in
            Button {
              token = entry
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                HStack {
                  Text(entry.label.isEmpty ? l.t("默认 Token", "Default token") : entry.label)
                  Spacer()
                  localState(entry.writes)
                }
                Text(
                  entry.isDefault && entry.allFeatures
                    ? l.t("全部未单独分配的功能", "All unassigned features")
                    : entry.products.map(\.rawValue).sorted().joined(separator: " · ")
                )
                .foregroundStyle(.secondary).font(.caption)
                if let result = checks[entry.id] { Text(result).font(.caption) }
              }
            }
          }
          Button(l.t("添加 Token…", "Add token…"), systemImage: "plus") {
            token = Token(isDefault: !account.tokens.contains(where: \.isDefault))
          }.accessibilityIdentifier("addToken")
          if !account.tokens.isEmpty {
            Button(l.t("验证连接", "Verify connection"), systemImage: "checkmark.shield") {
              Task { await checkTokens() }
            }.disabled(busy)
          }
        } header: {
          Text("API Token · " + account.tokens.count.formatted())
        } footer: {
          Text(
            l.t(
              "专用 Token 优先。本机允许写入后，仍需 Cloudflare 授权。",
              "Dedicated tokens take priority. Enabling local changes still requires Cloudflare permission."
            ))
        }
        Section(l.t("存储与集成", "Storage & integrations")) {
          ForEach(Integration.allCases) { kind in
            Button {
              integration = kind
            } label: {
              HStack {
                Text(kind.rawValue)
                Spacer()
                if let credential = account.connections[kind] { localState(credential.writes) }
                Image(
                  systemName: account.connections[kind] == nil
                    ? "plus.circle" : "checkmark.circle.fill")
              }
            }
          }
        }
        Section {
          TextField("http://host:port · socks5://host:port", text: $account.proxy)
        } header: {
          Text(l.t("账户代理", "Account proxy"))
        } footer: {
          if session.workspace.appProxy?.enabled == true {
            Text(l.t("当前使用应用代理，关闭后恢复此设置。", "The app proxy overrides this setting while enabled."))
          }
        }
      }
      .alert(l.t("请检查账户设置", "Check account settings"), isPresented: Binding(
        get: { !error.isEmpty }, set: { if !$0 { error = "" } }
      )) {
        Button(l.t("确定", "OK")) { error = "" }
      } message: {
        Text(error)
      }
      .navigationTitle(l.t("账户设置", "Account settings")).navigationBarTitleDisplayMode(.inline)
      .onAppear {
        guard !initialized else { return }
        initialized = true
        original = session.workspace.accounts.first { $0.id == account.id }
        if let original { account = original }
      }
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel"), action: close).accessibilityIdentifier("cancelAccount") }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("保存", "Save")) {
            do {
              // 其他窗口可能已撤销写入，旧草稿不能将其重新打开。
              guard initialized,
                session.workspace.accounts.first(where: { $0.id == account.id }) == original
              else {
                throw DeckError(
                  "账户设置已更改，请关闭并重新打开", "Account settings have changed. Close and reopen this editor."
                )
              }
              account.accountID = account.accountID.trimmed.lowercased()
              account.label = account.label.trimmed
              try session.save(account)
              close()
            } catch { self.error = error.localizedDescription }
          }.disabled(busy).accessibilityIdentifier("saveAccount")
        }
      }
      .sheet(item: $token) { value in TokenEditor(account: $account, token: value) { token = nil } }
      .sheet(item: $integration) { kind in
        ConnectionEditor(
          account: $account, kind: kind, value: account.connections[kind] ?? Connection()) { integration = nil }
      }
    }
  }
  private func checkTokens() async {
    busy = true
    defer { busy = false }
    do { try account.validate() } catch {
      self.error = error.localizedDescription
      return
    }
    checks = [:]
    for key in account.tokens {
      do {
        try await API(
          accountID: account.accountID, secret: key.secret, allowWrites: false, proxy: session.workspace.routed(account).effectiveProxy
        ).verify()
        checks[key.id] = l.t("有效", "Active")
      } catch { checks[key.id] = error.localizedDescription }
    }
  }
}

struct TokenEditor: View {
  @AppStorage("showCloudTokens") private var showCloudTokens = false
  @Environment(\.locale) private var l
  @Binding var account: Account
  @State var token: Token
  let close: () -> Void
  @State private var replacement = ""
  @State private var confirm = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(l.t("名称", "Name"), text: $token.label)
          SecureField(
            token.secret.isEmpty ? "API Token" : l.t("留空保留当前密钥", "Leave blank to keep current"),
            text: $replacement
          )
          .textInputAutocapitalization(.never).accessibilityIdentifier("tokenSecret")
          Toggle(l.t("允许修改资源", "Allow resource changes"), isOn: $token.writes)
        }
        Section {
          if token.isDefault {
            Toggle(l.t("所有未分配功能", "All unassigned features"), isOn: $token.allFeatures)
          }
          if !token.isDefault || !token.allFeatures {
            ForEach(
              Product.allCases.filter {
                showCloudTokens || ![.accountTokens, .userTokens].contains($0)
                  || token.products.contains($0)
              }
            ) { item in
              let owner = account.tokens.first {
                !$0.isDefault && $0.id != token.id && $0.covers(item)
              }
              Toggle(
                item.rawValue,
                isOn: Binding(
                  get: { token.products.contains(item) },
                  set: { new in
                    if new { token.products.insert(item) } else { token.products.remove(item) }
                  })
              ).disabled(owner != nil && !token.isDefault)
            }
          }
        } header: {
          Text(
            token.isDefault ? l.t("默认 Token", "Default token") : l.t("专用 Token", "Dedicated token"))
        }
        if account.tokens.contains(where: { $0.id == token.id }) {
          Button(l.t("从本机移除 Token…", "Remove local token…"), role: .destructive) { confirm = true }
        }
      }
      .navigationTitle("API Token").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { close() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("完成", "Done")) {
            if !replacement.trimmed.isEmpty { token.secret = replacement.trimmed }
            account.tokens.removeAll { $0.id == token.id }
            account.tokens.append(token)
            close()
          }.disabled(
            (replacement.trimmed.isEmpty && token.secret.isEmpty)
              || ((!token.isDefault || !token.allFeatures) && token.products.isEmpty)
              || (!token.isDefault && token.label.trimmed.isEmpty)
          )
          .accessibilityIdentifier("saveToken")
        }
      }
      .alert(l.t("从账户移除这个 Token？", "Remove token from this account?"), isPresented: $confirm) {
        Button(l.t("移除", "Remove"), role: .destructive) {
          account.tokens.removeAll { $0.id == token.id }
          close()
        }
        Button(l.t("取消", "Cancel"), role: .cancel) {}
      }
    }
  }
}

struct ConnectionEditor: View {
  @Environment(\.locale) private var l
  @Binding var account: Account
  let kind: Integration
  @State var value: Connection
  let close: () -> Void
  @State private var confirm = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          switch kind {
          case .headscale, .pangolin:
            TextField("https://host", text: $value.origin).keyboardType(.URL)
            if kind == .pangolin { TextField("Organization ID", text: $value.resource) }
          case .tailscale: TextField("Tailnet (–)", text: $value.resource)
          case .r2:
            TextField("Access Key ID", text: $value.accessKey)
            TextField(l.t("默认存储桶", "Default bucket"), text: $value.resource)
            TextField(l.t("公开链接域名 https://…", "Public origin https://…"), text: $value.origin)
              .keyboardType(.URL)
          case .resend: TextField(l.t("发信域名", "Sending domain"), text: $value.resource)
          }
          SecureField(
            kind == .resend ? l.t("发信密钥", "Sending key") : "Secret Key", text: $value.secret)
          if kind == .resend {
            SecureField(l.t("用量与日志密钥", "Usage & logs key"), text: $value.observe)
            SecureField(l.t("调度密钥", "Scheduling key"), text: $value.schedule)
          }
          Toggle(l.t("允许修改资源", "Allow resource changes"), isOn: $value.writes)
        }
        if account.connections[kind] != nil {
          Button(l.t("断开连接…", "Disconnect…"), role: .destructive) { confirm = true }
        }
      }.textInputAutocapitalization(.never).autocorrectionDisabled()
        .navigationTitle(kind.rawValue)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { close() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(l.t("完成", "Done")) {
              if value.origin.hasSuffix("/") { value.origin.removeLast() }
              if kind == .tailscale && value.resource.isEmpty { value.resource = "-" }
              account.connections[kind] = value
              close()
            }
          }
        }
        .alert(l.t("移除此连接？", "Remove this connection?"), isPresented: $confirm) {
          Button(l.t("移除", "Remove"), role: .destructive) {
            account.connections[kind] = nil
            close()
          }
          Button(l.t("取消", "Cancel"), role: .cancel) {}
        }
    }
  }
}
