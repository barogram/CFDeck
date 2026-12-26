import SwiftUI

struct EmailRouting: View {
  let api: API
  let accountID: String
  let zone: Zone
  @Environment(\.locale) private var locale
  @State private var rules: [JSON] = []
  @State private var addresses: [JSON] = []
  @State private var verifiedCount: Int?
  @State private var catchAll: JSON?
  @State private var status = ""
  @State private var error: String?
  @State private var busy = false
  @State private var loaded = false
  @State private var page = 1
  @State private var editor: EmailEditor?
  @State private var deleting: JSON?
  @State private var address = ""
  @State private var addingAddress = false
  @State private var removingAddress: JSON?
  @State private var addressConfirmation = ""
  private var path: String { "/zones/\(zone.id)/email/routing" }
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  private var pageSummary: some View {
    let flags = rules.compactMap { row -> Bool? in
      if case .bool(let flag) = row["enabled"] { return flag }
      return nil
    }
    let complete = flags.count == rules.count
    return ListMetricStrip(metrics: [
      (text("本页规则", "Rules on page"), rules.count.formatted()),
      (text("本页启用", "Enabled on page"), complete ? flags.filter { $0 }.count.formatted() : "—"),
      (text("已验证地址", "Verified addresses"), verifiedCount?.formatted() ?? "—"),
    ])
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      Section(text("路由状态", "Routing status")) {
        Text(status.isEmpty ? "—" : status)
        if loaded { pageSummary }
        NavigationLink(text("收信设置与 MX / SPF", "Mail delivery & MX / SPF")) {
          EmailDNSView(mail: api, zone: zone) { await load() }
        }
      }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(text("重试", "Retry")) { Task { await load() } }
        }
      }
      Section(text("转发规则", "Forwarding rules")) {
        ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
          VStack(alignment: .leading, spacing: 6) {
            Text(ruleName(rule)).font(.headline)
            Text(actionSummary(rule)).font(.caption).foregroundStyle(.secondary)
            if case .bool(let enabled) = rule["enabled"] {
              ListStatus(text: enabled ? text("已启用", "Enabled") : text("已停用", "Disabled"),
                color: enabled ? .green : .secondary)
            }
            HStack {
              WriteButton(api: api, title: text("编辑…", "Edit…"), icon: "pencil", resume: true) {
                editor = EmailEditor(rule: rule, catchAll: false)
              }.buttonStyle(.borderless).disabled(busy).accessibilityIdentifier("editMailRule")
              Button(text("删除…", "Delete…"), role: .destructive) { deleting = rule }
                .buttonStyle(.borderless).disabled(!api.allowWrites || busy)
            }
          }
        }
        if loaded && rules.isEmpty && !busy {
          EmptyResource(title: text("没有转发规则", "No forwarding rules"), systemImage: "envelope") {
            WriteButton(api: api, title: text("添加规则…", "Add rule…"), resume: true) {
              editor = EmailEditor(rule: nil, catchAll: false)
            }.disabled(busy)
          }
        }
        if page > 1 || rules.count >= 50 {
          HStack {
            Button(text("上一页", "Previous")) {
              page -= 1
              Task { await load() }
            }.disabled(page <= 1 || busy)
            Spacer()
            Text(String(page)).monospacedDigit()
            Spacer()
            Button(text("下一页", "Next")) {
              page += 1
              Task { await load() }
            }.disabled(rules.count < 50 || busy)
          }.buttonStyle(.borderless)
        }
      }
      Section("Catch-all") {
        if let catchAll {
          if case .bool(let active) = catchAll["enabled"] {
            ListStatus(text: active ? text("已启用", "Enabled") : text("已停用", "Disabled"), color: active ? .green : .secondary)
          }
          Text(actionSummary(catchAll))
          WriteButton(
            api: api, title: text("配置 Catch-all…", "Configure catch-all…"), icon: "pencil",
            resume: true
          ) {
            editor = EmailEditor(rule: catchAll, catchAll: true)
          }.disabled(busy)
        } else if busy {
          ProgressView()
        } else {
          Button(text("重新加载", "Reload")) { Task { await load() } }
        }
      }
      Section(text("目的地址", "Destination addresses")) {
        ForEach(Array(addresses.enumerated()), id: \.offset) { _, item in
          VStack(alignment: .leading) {
            Text(item["email"].string)
            Text(
              item.verifiedEmail != nil
                ? text("已验证", "Verified") : text("等待验证", "Awaiting verification")
            ).font(.caption).foregroundStyle(.secondary)
            Button(text("删除目的地址…", "Delete destination…"), role: .destructive) {
              addressConfirmation = ""
              removingAddress = item
            }.buttonStyle(.borderless).disabled(!api.allowWrites || busy)
          }
        }
        if loaded && addresses.isEmpty && error == nil {
          Text(text("没有目的地址", "No destination addresses")).foregroundStyle(.secondary)
        }
        WriteButton(api: api, title: text("验证新地址…", "Verify new address…"), resume: true) {
          addingAddress = true
        }
        .disabled(busy)
      }
    }.navigationTitle(zone.name)
      .navigationSubtitle(text("邮件路由", "Email Routing"))
      .toolbar {
        WriteButton(api: api, title: text("添加规则…", "Add rule…"), resume: true) {
          editor = EmailEditor(rule: nil, catchAll: false)
        }.disabled(busy || !loaded)
      }
      .overlay { if busy { ProgressView() } }
      .refreshable { await load() }.task { await load() }
      .sheet(item: $editor) { item in
        EmailRuleForm(
          api: api, zone: zone, addresses: addresses.compactMap(\.verifiedEmail),
          draft: MailRuleDraft(original: item.rule, catchAll: item.catchAll)
        ) { verified in
          await load()
          if !verified {
            self.error = text(
              "已提交，但未能核对保存结果。请刷新后检查规则",
              "Submitted, but verification failed. Refresh to check the rule.")
          }
        }
      }
      .confirmationDialog(
        text("删除规则", "Delete rule"),
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
        titleVisibility: .visible
      ) {
        Button(text("删除", "Delete"), role: .destructive) {
          if let original = deleting {
            deleting = nil
            Task { await removeRule(original) }
          }
        }
      } message: {
        Text(deleting.map(ruleName) ?? "")
      }
      .alert(
        text("删除账户级目的地址", "Delete account-wide destination"),
        isPresented: Binding(
          get: { removingAddress != nil }, set: { if !$0 { removingAddress = nil } })
      ) {
        TextField(
          text("输入完整邮箱地址确认", "Type the complete email address to confirm"),
          text: $addressConfirmation
        ).textInputAutocapitalization(.never).autocorrectionDisabled()
        Button(text("取消", "Cancel"), role: .cancel) { removingAddress = nil }
        Button(text("删除", "Delete"), role: .destructive) {
          if let original = removingAddress { Task { await removeAddress(original) } }
        }
      } message: {
        Text(
          text(
            "此地址由整个 Cloudflare 账户共用，其他域名的转发规则也可能受影响。请确认所有相关规则已处理",
            "This destination is shared across the Cloudflare account. Forwarding rules in other zones may be affected. Resolve their references first"
          ) + "\n" + (removingAddress?["email"].string ?? ""))
      }
      .alert(text("验证目的地址", "Verify destination"), isPresented: $addingAddress) {
        TextField(text("邮箱地址", "Email address"), text: $address).textInputAutocapitalization(.never)
        Button(text("取消", "Cancel"), role: .cancel) {}
        Button(text("发送验证邮件", "Send verification")) {
          Task {
            await change(
              "POST", "/accounts/\(accountID)/email/routing/addresses", ["email": .string(address)])
          }
        }
      }
  }
  private func ruleName(_ rule: JSON) -> String {
    rule["matchers"].items.first?["value"].string ?? rule["name"].string
  }
  private func actionSummary(_ rule: JSON) -> String {
    rule["actions"].items.map { action in
      let type: String
      switch action["type"].string {
      case "forward": type = text("转发", "Forward")
      case "drop": type = text("丢弃", "Drop")
      case "worker": type = "Worker"
      default: type = action["type"].string
      }
      let values = action["value"].items.map(\.string)
      return type + (values.isEmpty ? "" : " → " + values.joined(separator: ", "))
    }.joined(separator: "\n")
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    loaded = false
    do {
      let data = try await api.json("GET", path)
      status = RoutingState(data).label(locale)
    } catch {
      status = RoutingState.unknown.label(locale)
      self.error = error.localizedDescription
    }
    do {
      let result = try await api.json(
        "GET", path + "/rules", query: ["page": String(page), "per_page": "50"])
      guard case .array(let items) = result else { throw DeckError.unexpected }
      rules = items
      loaded = true
    } catch {
      rules = []
      self.error = error.localizedDescription
    }
    do {
      catchAll = try await api.json("GET", path + "/rules/catch_all")
    } catch {
      catchAll = nil
      self.error = error.localizedDescription
    }
    do {
      addresses = try await api.mailAddresses()
      verifiedCount = addresses.compactMap(\.verifiedEmail).count
    } catch {
      addresses = []
      verifiedCount = nil
      self.error = error.localizedDescription
    }
  }
  @MainActor private func removeRule(_ original: JSON) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      try await dnsVerifyZone(api, zone)
      let id = original.first("id", "tag")
      guard !id.isEmpty else { throw DeckError.unexpected }
      let target = path + "/rules/" + id.segment
      guard try await api.json("GET", target) == original
      else { throw DeckError.conflict }
      _ = try await api.json("DELETE", target)
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
  @MainActor private func removeAddress(_ original: JSON) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      guard case .string(let email) = original["email"], addressConfirmation == email,
        case .string(let id) = original["id"], !id.isEmpty
      else { throw DeckError("请完整输入邮箱地址", "Enter the complete email address") }
      let target = "/accounts/\(accountID)/email/routing/addresses/" + id.segment
      guard try await api.json("GET", target) == original
      else { throw DeckError.conflict }
      _ = try await api.json("DELETE", target)
      removingAddress = nil
      busy = false
      await load()
    } catch {
      busy = false
      removingAddress = nil
      self.error = error.localizedDescription
    }
  }
  @MainActor private func change(_ method: String, _ path: String, _ body: JSON?) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      _ = try await api.json(method, path, body: body)
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
}
private struct EmailEditor: Identifiable {
  let id = UUID()
  let rule: JSON?
  let catchAll: Bool
}

private struct EmailRuleForm: View {
  let api: API
  let zone: Zone
  let addresses: [String]
  @State var draft: MailRuleDraft
  let refresh: (Bool) async -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var confirming = false
  @State private var busy = false
  @State private var error: String?

  private var summary: String {
    let label = draft.catchAll ? "Catch-all · " + zone.name : draft.alias.trimmed
    let target: String
    switch draft.action {
    case "forward": target = draft.destination
    case "worker": target = "Worker · " + draft.worker.trimmed
    default: target = locale.t("丢弃", "Drop")
    }
    let status = draft.enabled ? locale.t("启用", "Enabled") : locale.t("停用", "Disabled")
    return "\(label)\n→ \(target)\n\(status)"
  }

  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: api)
        if !draft.catchAll {
          Section(zone.name) {
            TextField(locale.t("规则名称（可选）", "Rule name (optional)"), text: $draft.name)
            TextField(locale.t("邮箱别名", "Email alias"), text: $draft.alias)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
              .keyboardType(.emailAddress).accessibilityIdentifier("mailAlias")
            Button(locale.t("生成随机别名", "Generate alias")) {
              draft.alias =
                "mail." + String(UUID().uuidString.prefix(8)).lowercased() + "@" + zone.name
            }
          }
        }
        Section {
          Toggle(locale.t("启用", "Enabled"), isOn: $draft.enabled)
            .accessibilityIdentifier("mailEnabled")
          Picker(locale.t("处理方式", "Action"), selection: $draft.action) {
            Text(locale.t("转发", "Forward")).tag("forward")
            Text(locale.t("丢弃", "Drop")).tag("drop")
            Text("Email Worker").tag("worker")
          }
          if draft.action == "forward" {
            Picker(locale.t("已验证地址", "Verified destination"), selection: $draft.destination) {
              Text(locale.t("选择地址", "Choose destination")).tag("")
              if !draft.destination.isEmpty && !addresses.contains(draft.destination) {
                Text(draft.destination).tag(draft.destination)
              }
              ForEach(addresses, id: \.self) { Text($0).tag($0) }
            }
            if addresses.isEmpty {
              Text(locale.t("请先在邮件路由中验证目的地址", "Verify a destination in Email Routing first."))
                .font(.footnote).foregroundStyle(.secondary)
            }
          } else if draft.action == "worker" {
            TextField(locale.t("Worker 名称", "Worker name"), text: $draft.worker)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
          }
        }
      }
      .navigationTitle(draft.catchAll ? "Catch-all" : locale.t("转发规则", "Forwarding rule"))
      .scrollDismissesKeyboard(.interactively)
      .disabled(busy)
      .overlay { if busy { ProgressView() } }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(locale.t("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(locale.t("保存", "Save")) {
            do {
              _ = try draft.payload(zone: zone)
              confirming = true
            } catch { self.error = error.localizedDescription }
          }
          .accessibilityIdentifier("saveMailRule")
          .disabled(busy || !api.allowWrites)
        }
      }
      .alert(locale.t("保存转发规则？", "Save routing rule?"), isPresented: $confirming) {
        Button(locale.t("取消", "Cancel"), role: .cancel) {}
        Button(locale.t("确认保存", "Confirm save")) { Task { await save() } }
      } message: {
        Text(summary)
      }
      .alert(
        locale.t("未能保存规则", "Couldn’t save rule"),
        isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button(locale.t("好", "OK"), role: .cancel) {}
      } message: {
        Text(error ?? "")
      }
    }
    .interactiveDismissDisabled(busy)
  }

  @MainActor private func save() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let verified = try await draft.save(api: api, zone: zone)
      await refresh(verified)
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
