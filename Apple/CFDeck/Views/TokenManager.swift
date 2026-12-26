import SwiftUI

struct TokenManager: View {
  let account: Account
  @Environment(\.locale) private var l
  @State private var configuring = false
  @State private var owner = TokenOwner.account

  var body: some View {
    VStack(spacing: 0) {
      Picker(l.t("令牌归属", "Token owner"), selection: $owner) {
        Text(l.t("账户令牌", "Account tokens")).tag(TokenOwner.account)
        Text(l.t("用户令牌", "User tokens")).tag(TokenOwner.user)
      }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
      if let api = account.api(owner.product), let key = account.token(for: owner.product) {
        TokenInventory(
          account: account, service: TokenService(api: api, owner: owner),
          credential: key.label.isEmpty ? l.t("默认 Token", "Default token") : key.label,
          configuring: $configuring
        )
        .id(owner)
      } else {
        ConfigureAccount(account: account, feature: owner.product.rawValue)
      }
    }
    // Catalyst 下与新建令牌共用列表的弹窗宿主会导致账户操作无法关闭弹窗。
    .sheet(isPresented: $configuring) {
      AccountEditor(account: account) { configuring = false }
    }
    .navigationSubtitle(l.t("权限与有效期", "Permissions and expiry"))
    .navigationTitle(l.t("API 令牌管理", "API token management")).navigationBarTitleDisplayMode(.inline)
  }
}

private struct TokenInventory: View {
  let account: Account
  let service: TokenService
  let credential: String
  @Binding var configuring: Bool
  @Environment(\.locale) private var l
  @State private var search = ""
  @State private var rows: [JSON] = []
  @State private var page = 0
  @State private var more = false
  @State private var loading = false
  @State private var error = ""
  @State private var needsPermission = false
  @State private var creating = false
  @State private var status = ""

  private var filtered: [JSON] {
    rows.filter { row in
      (status.isEmpty || status == row["status"].string)
        && (search.isEmpty || row["name"].string.localizedCaseInsensitiveContains(search)
          || row["id"].string.contains(search))
    }
  }
  var body: some View {
    List {
      Section {
        Button {
          configuring = true
        } label: {
          LabeledContent(account.label, value: credential).foregroundStyle(.primary)
        }.accessibilityIdentifier("configureTokenAccount")
        ReadOnlyNotice(api: service.api)
      } footer: {
        Text(
          service.owner == .account
            ? l.t("归属当前账户，适合部署和自动化", "Owned by this account for deployments and automation")
            : l.t("归属当前凭证对应的用户，可能涉及多个账户", "Owned by the credential's user and may span accounts"))
      }
      if !error.isEmpty {
        Section {
          Text(error).font(.callout)
          if needsPermission {
            Text(
              service.owner == .account
                ? l.t(
                  "请检查 Account API Tokens Read 或 Write 权限",
                  "Check Account API Tokens Read or Write.")
                : l.t(
                  "查看需要 API Tokens Read。管理请使用 Create additional tokens 模板单独创建凭证。",
                  "Viewing requires API Tokens Read. For changes, use the Create additional tokens template."
                )
            )
            .font(.footnote).foregroundStyle(.secondary)
            Link(
              l.t("查看权限说明", "Permission guide"),
              destination: URL(
                string:
                  "https://developers.cloudflare.com/fundamentals/api/how-to/create-via-api/")!)
          }
          Button(l.t("重试", "Retry")) { Task { await load() } }
        }
      }
      if page > 0 {
        ListMetricStrip(metrics: [
          (more ? l.t("已载入令牌", "Loaded tokens") : l.t("令牌", "Tokens"), rows.count.formatted()),
          (l.t("有效", "Active"), rows.filter { $0["status"] == "active" }.count.formatted()),
          (l.t("已停用", "Disabled"), rows.filter { $0["status"] == "disabled" }.count.formatted()),
          (l.t("已过期", "Expired"), rows.filter { $0["status"] == "expired" }.count.formatted()),
        ])
      }
      if !rows.isEmpty {
        Picker(l.t("状态", "Status"), selection: $status) {
          Text(l.t("全部", "All")).tag("")
          ForEach(["active", "disabled", "expired"], id: \.self) { value in
            Text(tokenStatus(value, l)).tag(value)
          }
        }
      }
      ForEach(filtered, id: \.["id"].string) { row in
        HStack {
          NavigationLink {
            CloudTokenDetail(account: account, service: service, row: row) {
              Task { await load() }
            }
          } label: {
            tokenLabel(row)
          }
          if service.api.allowWrites && !row["name"].string.isEmpty {
            ConfirmRowDeletion(name: row["name"].string,
              resource: l.t("云端令牌（相关服务将失去访问权限）", "Cloud token (clients will lose access)")) { typed in
              let live = try await service.detail(row["id"].string)
              guard row["modified_on"] == .null || row["modified_on"] == live["modified_on"]
              else { throw DeckError.conflict }
              try await service.revoke(live, confirmation: typed)
              await load()
            }.disabled(loading)
          }
        }
      }
      if loading {
        ProgressView()
      } else if more {
        Button(l.t("载入更多", "Load more")) { Task { await load(next: true) } }
      } else if error.isEmpty && filtered.isEmpty {
        if search.isEmpty && status.isEmpty {
          EmptyResource(title: l.t("暂无令牌", "No tokens"), systemImage: "key") {
            WriteButton(api: service.api, title: l.t("创建令牌…", "Create token…"), resume: true) {
              creating = true
            }
            .disabled(needsPermission)
          }
        } else {
          ContentUnavailableView.search(text: search)
        }
      }
    }
    .searchable(text: $search, prompt: l.t("搜索已载入的令牌名称或 ID", "Find a loaded token by name or ID"))
    .toolbar {
      Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
        .disabled(loading)
      WriteButton(api: service.api, title: l.t("创建令牌…", "Create token…"), resume: true) {
        creating = true
      }
      .accessibilityIdentifier("createCloudToken").disabled(loading || needsPermission)
    }
    .sheet(isPresented: $creating) {
      CloudTokenEditor(account: account, service: service, original: nil) { Task { await load() } }
    }
    .refreshable { await load() }
    .task { if page == 0 { await load() } }
  }

  private func tokenLabel(_ row: JSON) -> some View {
    let state = row["status"].string
    let name = Text(row["name"].string).font(.headline)
    let badge = ListStatus(text: tokenStatus(state, l),
      color: state == "active" ? .green : state == "expired" ? .orange : .secondary)
    let count: Int?
    if case .array(let values) = row["policies"] { count = values.count } else { count = nil }
    let policies = Text(count.map { l.t("\($0) 项授权策略", "\($0) policies") } ?? "—")
      .font(.caption).foregroundStyle(.secondary)
    let date = row["expires_on"].string
    let expiry = Text(date.isEmpty ? "—" : l.t("到期 ", "Expires ") + listDate(date, locale: l))
      .font(.caption).foregroundStyle(.secondary)
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        name.frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
        badge.frame(width: 92, alignment: .leading)
        policies.frame(width: 112, alignment: .leading)
        expiry.frame(width: 180, alignment: .trailing)
      }
      VStack(alignment: .leading, spacing: 5) {
        name
        HStack { badge; policies }
        if !date.isEmpty { expiry }
      }
    }
  }

  private func load(next: Bool = false) async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let target = next ? page + 1 : 1
      let result = try await service.list(page: target)
      guard !Task.isCancelled else { return }
      var seen = Set<String>()
      let merged = ((next ? rows : []) + result.rows).filter {
        seen.insert($0["id"].string).inserted
      }
      more = result.more && (!next || merged.count > rows.count)
      rows = merged
      page = target
      error = ""
      needsPermission = false
    } catch {
      guard !Task.isCancelled else { return }
      if !next {
        rows = []
        more = false
      }
      needsPermission = (error as? DeckError)?.status == 403
      self.error = error.localizedDescription
    }
  }
}

private func tokenStatus(_ value: String, _ l: Locale) -> String {
  switch value {
  case "active": return l.t("已启用", "Active")
  case "disabled": return l.t("已停用", "Disabled")
  case "expired": return l.t("已过期", "Expired")
  default: return value
  }
}

private struct CloudTokenDetail: View {
  let account: Account
  let service: TokenService
  let row: JSON
  let changed: () -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var live: JSON?
  @State private var error = ""
  @State private var busy = false
  @State private var editing = false
  @State private var action: Action?
  @State private var confirmation = ""
  @State private var secret = ""

  private enum Action { case enable, disable, roll, revoke }
  private var name: String { (live ?? row)["name"].string }
  private func title(_ action: Action) -> String {
    switch action {
    case .enable: return l.t("启用令牌", "Enable token")
    case .disable: return l.t("停用令牌", "Disable token")
    case .roll: return l.t("轮换密钥", "Roll secret")
    case .revoke: return l.t("删除云端令牌", "Delete cloud token")
    }
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: service.api)
      if busy { ProgressView() }
      if !error.isEmpty {
        Text(error).foregroundStyle(.red)
        Button(l.t("刷新", "Refresh")) { Task { await refresh() } }
      }
      if let live {
        Section {
          LabeledContent(l.t("状态", "Status"), value: tokenStatus(live["status"].string, l))
          LabeledContent("ID", value: live["id"].string).font(.caption.monospaced()).textSelection(
            .enabled)
          ForEach(["not_before", "expires_on", "last_used_on", "modified_on"], id: \.self) { key in
            if !live[key].string.isEmpty {
              let titles = [
                "not_before": l.t("生效", "Valid from"), "expires_on": l.t("到期", "Expires"),
                "last_used_on": l.t("上次使用", "Last used"), "modified_on": l.t("上次修改", "Modified"),
              ]
              LabeledContent(titles[key] ?? key, value: listDate(live[key].string, locale: l)).font(.caption)
            }
          }
        }
        Section(l.t("授权策略", "Policies")) {
          ForEach(live["policies"].items, id: \.self) { rule in
            let labels = rule["permission_groups"].items.map { $0.first("name", "id") }
            if let policy = try? TokenPolicy.decode(rule, accountID: service.api.accountID) {
              PolicySummary(policy: policy, labels: labels, account: account)
            } else {
              Text(rule.redacted.pretty).font(.caption.monospaced()).textSelection(.enabled)
            }
          }
        }
        if !live["condition"].fields.isEmpty {
          Section(l.t("访问限制", "Restrictions")) {
            Text(live["condition"].pretty).font(.caption.monospaced()).textSelection(.enabled)
          }
        }
        Section {
            if ["active", "disabled"].contains(live["status"].string) {
            WriteButton(
              api: service.api, title: l.t("编辑权限与有效期…", "Edit token…"), icon: "pencil", resume: true
            ) { editing = true }
              let toggle: Action = live["status"].string == "active" ? .disable : .enable
            WriteButton(api: service.api, title: title(toggle) + "…", icon: "power") {
              action = toggle
            }
            WriteButton(api: service.api, title: title(.roll) + "…", icon: "arrow.clockwise") {
              action = .roll
            }
            }
          WriteButton(api: service.api, title: title(.revoke) + "…", icon: "trash") {
              confirmation = ""
              action = .revoke
          }.foregroundStyle(.red)
          }
      }
    }.disabled(busy)
      .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
      .refreshable { await refresh() }.task { await refresh() }
      .sheet(isPresented: $editing) {
        if let live {
          CloudTokenEditor(account: account, service: service, original: live) {
            changed()
            Task { await refresh() }
          }
        }
      }
      .sheet(isPresented: Binding(get: { !secret.isEmpty }, set: { if !$0 { secret = "" } })) {
        TokenSecret(value: secret) {
          secret = ""
          changed()
          Task { await refresh() }
        }
      }
      .alert(
        action.map(title) ?? "",
        isPresented: Binding(
          get: { action != nil },
          set: { if !$0 { action = nil } }), presenting: action
      ) { op in
        if op == .revoke {
          TextField(name, text: $confirmation).autocorrectionDisabled().textInputAutocapitalization(
            .never)
        }
        Button(title(op), role: op == .enable ? nil : .destructive) {
          Task { await perform(op) }
        }.disabled(op == .revoke && confirmation != name)
        Button(l.t("取消", "Cancel"), role: .cancel) {}
      } message: { op in
        switch op {
        case .revoke:
          Text(
            l.t(
              "所有使用此令牌的服务将失去访问权限。输入名称确认删除\n",
              "All integrations using this token will lose access. Type its name to delete it.\n")
              + name)
        case .roll:
          Text(
            l.t(
              "旧密钥将立即失效。请更新所有使用它的服务和本地配置。\n",
              "The old secret will stop working immediately. Update all clients and local credentials.\n"
            ) + name)
        case .disable:
          Text(
            l.t("使用此令牌的服务将暂停访问\n", "Access will be suspended for all clients using this token.\n")
              + name)
        case .enable: Text(name)
        }
      }
  }

  private func refresh() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      live = try await service.detail(row["id"].string)
      error = ""
    } catch {
      live = nil
      self.error = error.localizedDescription
    }
  }

  private func perform(_ op: Action) async {
    guard let live, !busy else { return }
    busy = true
    do {
      switch op {
      case .revoke:
        try await service.revoke(live, confirmation: confirmation)
        changed()
        dismiss()
      case .roll: secret = try await service.roll(live)
      case .disable, .enable:
        try await service.setEnabled(live, enabled: op == .enable)
        changed()
        busy = false
        await refresh()
      }
    } catch { self.error = error.localizedDescription }
    busy = false
  }
}

struct TokenSecret: View {
  let value: String
  let done: () -> Void
  @Environment(\.locale) private var l
  @Environment(\.scenePhase) private var phase
  @State private var visible = false
  @State private var copied = false
  @State private var saved = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          if visible && phase == .active {
            Text(value).font(.body.monospaced()).privacySensitive()
          }
          Button(visible ? l.t("隐藏密钥", "Hide secret") : l.t("显示密钥", "Reveal secret")) {
            visible.toggle()
          }
          Button(copied ? l.t("已复制，有效期 60 秒", "Copied for 60 seconds") : l.t("复制密钥", "Copy secret"))
          {
            UIPasteboard.general.setItems(
              [["public.utf8-plain-text": value]],
              options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
            copied = true
          }
        } footer: {
          Text(
            l.t(
              "关闭后无法再次查看。请先存到安全位置，CFDeck 不会自动保存新密钥。",
              "Save the secret securely before closing. It cannot be viewed again and is not saved automatically."
            ))
        }
        Toggle(l.t("我已保存密钥", "I saved the secret"), isOn: $saved)
      }
      .navigationTitle(l.t("新密钥", "New secret"))
      .toolbar { Button(l.t("完成", "Done"), action: done).disabled(!saved) }
    }.interactiveDismissDisabled()
      .onChange(of: phase) { _, state in if state != .active { visible = false } }
  }
}
