import SwiftUI

struct EmailRouting: View {
  let api: API
  let accountID: String
  let zone: Zone
  @Environment(\.locale) private var locale
  @State private var rules: [[String: Any]] = []
  @State private var addresses: [[String: Any]] = []
  @State private var catchAll: [String: Any] = [:]
  @State private var status = ""
  @State private var error: String?
  @State private var busy = false
  @State private var loaded = false
  @State private var page = 1
  @State private var editor: EmailEditor?
  @State private var deleting: [String: Any]?
  @State private var address = ""
  @State private var addingAddress = false
  @State private var removingAddress: [String: Any]?
  @State private var addressConfirmation = ""
  private var path: String { "/zones/\(zone.id)/email/routing" }
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      Section(text("路由状态", "Routing status")) {
        Text(status.isEmpty ? "—" : status)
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
            Text(
              (rule["enabled"] as? Bool ?? false) ? text("已启用", "Enabled") : text("已停用", "Disabled")
            ).font(.caption)
            HStack {
              WriteButton(api: api, title: text("编辑…", "Edit…"), icon: "pencil", resume: true) {
                editor = EmailEditor(rule: rule, catchAll: false)
              }.buttonStyle(.borderless)
              Button(text("删除…", "Delete…"), role: .destructive) { deleting = rule }
                .buttonStyle(.borderless).disabled(!api.allowWrites || busy)
            }
          }
        }
        if loaded && rules.isEmpty && !busy {
          EmptyResource(title: text("没有转发规则", "No forwarding rules"), systemImage: "envelope") {
            WriteButton(api: api, title: text("添加规则…", "Add rule…"), resume: true) {
              editor = EmailEditor(rule: [:], catchAll: false)
            }.disabled(busy)
          }
        }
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
        }
      }
      Section("Catch-all") {
        Text(actionSummary(catchAll))
        WriteButton(
          api: api, title: text("配置 Catch-all…", "Configure catch-all…"), icon: "pencil",
          resume: true
        ) {
          editor = EmailEditor(rule: catchAll, catchAll: true)
        }.disabled(busy)
      }
      Section(text("目的地址", "Destination addresses")) {
        ForEach(Array(addresses.enumerated()), id: \.offset) { _, item in
          VStack(alignment: .leading) {
            Text(item["email"] as? String ?? "")
            Text(
              item["verified"] is String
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
    }.navigationTitle(text("邮件路由", "Email Routing"))
      .toolbar {
        WriteButton(api: api, title: text("添加规则…", "Add rule…"), resume: true) {
          editor = EmailEditor(rule: [:], catchAll: false)
        }.disabled(busy || !loaded)
      }
      .overlay { if busy { ProgressView() } }
      .refreshable { await load() }.task { await load() }
      .sheet(item: $editor) { item in
        EmailRuleForm(
          api: api, path: path, zone: zone, rule: item.rule, catchAll: item.catchAll,
          addresses: addresses
        ) { await load() }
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
          ) + "\n" + (removingAddress?["email"] as? String ?? ""))
      }
      .alert(text("验证目的地址", "Verify destination"), isPresented: $addingAddress) {
        TextField(text("邮箱地址", "Email address"), text: $address).textInputAutocapitalization(.never)
        Button(text("取消", "Cancel"), role: .cancel) {}
        Button(text("发送验证邮件", "Send verification")) {
          Task {
            await change(
              "POST", "/accounts/\(accountID)/email/routing/addresses", ["email": address])
          }
        }
      }
  }
  private func ruleName(_ rule: [String: Any]) -> String {
    let matcher = (rule["matchers"] as? [[String: Any]])?.first
    return matcher?["value"] as? String ?? rule["name"] as? String ?? "Catch-all"
  }
  private func actionSummary(_ rule: [String: Any]) -> String {
    ((rule["actions"] as? [[String: Any]]) ?? []).map { action in
      let type = action["type"] as? String ?? ""
      let values = action["value"] as? [String] ?? []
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
      let data = try await emailResult(api, "GET", path)
      status =
        (data as? [String: Any])?["enabled"] as? Bool == true
        ? text("已启用", "Enabled") : text("未启用", "Not enabled")
    } catch { self.error = error.localizedDescription }
    do {
      rules =
        try await emailResult(
          api, "GET", path + "/rules", query: ["page": String(page), "per_page": "50"])
        as? [[String: Any]] ?? []
      loaded = true
    } catch {
      rules = []
      self.error = error.localizedDescription
    }
    do {
      catchAll =
        try await emailResult(api, "GET", path + "/rules/catch_all") as? [String: Any] ?? [:]
    } catch { self.error = error.localizedDescription }
    do { addresses = try await emailAddresses(api, accountID: accountID) } catch {
      addresses = []
      self.error = error.localizedDescription
    }
  }
  @MainActor private func removeRule(_ original: [String: Any]) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      try await dnsVerifyZone(api, zone)
      guard let id = original["id"] as? String else { throw DeckError.unexpected }
      let target = path + "/rules/" + id.segment
      guard let latest = try await emailResult(api, "GET", target) as? [String: Any],
        NSDictionary(dictionary: latest).isEqual(to: original)
      else { throw DeckError.conflict }
      _ = try await emailResult(api, "DELETE", target)
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
  @MainActor private func removeAddress(_ original: [String: Any]) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      guard let email = original["email"] as? String, addressConfirmation == email,
        let id = original["id"] as? String
      else { throw DeckError("请完整输入邮箱地址", "Enter the complete email address") }
      let target = "/accounts/\(accountID)/email/routing/addresses/" + id.segment
      guard let latest = try await emailResult(api, "GET", target) as? [String: Any],
        NSDictionary(dictionary: latest).isEqual(to: original)
      else { throw DeckError.conflict }
      _ = try await emailResult(api, "DELETE", target)
      removingAddress = nil
      busy = false
      await load()
    } catch {
      busy = false
      removingAddress = nil
      self.error = error.localizedDescription
    }
  }
  @MainActor private func change(_ method: String, _ path: String, _ body: [String: Any]?) async {
    guard api.allowWrites && !busy else { return }
    busy = true
    do {
      _ = try await emailResult(api, method, path, body: body)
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
  let rule: [String: Any]
  let catchAll: Bool
}
private func emailResult(
  _ api: API, _ method: String, _ path: String, query: [String: String] = [:],
  body: [String: Any]? = nil
) async throws -> Any {
  let data = try await api.request(
    method, path, query: query,
    body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
  let json = try JSONSerialization.jsonObject(with: data)
  return (json as? [String: Any])?["result"] ?? json
}
private struct EmailRuleForm: View {
  let api: API
  let path: String
  let zone: Zone
  let rule: [String: Any]
  let catchAll: Bool
  let addresses: [[String: Any]]
  let refresh: () async -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var alias = ""
  @State private var name = ""
  @State private var action = "forward"
  @State private var destination = ""
  @State private var enabled = true
  @State private var confirmed = false
  @State private var busy = false
  @State private var error: String?
  @State private var editable = true
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: api)
        if !catchAll {
          TextField(text("规则名称", "Rule name"), text: $name)
          TextField(text("邮箱别名", "Email alias"), text: $alias).textInputAutocapitalization(.never)
          Button(text("生成随机别名", "Generate alias")) {
            alias = "mail." + String(UUID().uuidString.prefix(8)).lowercased() + "@" + zone.name
          }
        }
        Toggle(text("启用", "Enabled"), isOn: $enabled)
        Picker(text("处理方式", "Action"), selection: $action) {
          Text(text("转发", "Forward")).tag("forward")
          Text(text("丢弃", "Drop")).tag("drop")
          Text("Email Worker").tag("worker")
        }
        if action == "forward" {
          Picker(text("已验证地址", "Verified destination"), selection: $destination) {
            Text(text("选择地址", "Choose destination")).tag("")
            ForEach(
              addresses.compactMap { $0["verified"] is String ? $0["email"] as? String : nil },
              id: \.self
            ) { Text($0).tag($0) }
          }
        }
        if action == "worker" {
          TextField(text("Worker 名称", "Worker name"), text: $destination)
            .textInputAutocapitalization(.never)
        }
        Toggle(text("确认保存", "Confirm change"), isOn: $confirmed)
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle(catchAll ? "Catch-all" : text("转发规则", "Forwarding rule"))
        .task {
          editable = emailEditable(rule, catchAll: catchAll)
          if !editable {
            error = text(
              "此规则包含多项或未知条件/动作，请在 Cloudflare 编辑以保留原配置",
              "This rule has multiple or unsupported matchers/actions. Edit it in Cloudflare to preserve its behavior"
            )
          }
          name = rule["name"] as? String ?? ""
          alias = ((rule["matchers"] as? [[String: Any]])?.first?["value"] as? String) ?? ""
          enabled = rule["enabled"] as? Bool ?? true
          let first = (rule["actions"] as? [[String: Any]])?.first
          action = first?["type"] as? String ?? "forward"
          destination = (first?["value"] as? [String])?.first ?? ""
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(text("取消", "Cancel")) { dismiss() }.disabled(busy)
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(text("保存", "Save")) { Task { await save() } }.disabled(
              busy || !confirmed || !api.allowWrites || !editable)
          }
        }
    }
  }
  @MainActor private func save() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites && editable && emailEditable(rule, catchAll: catchAll) else {
        throw DeckError.denied
      }
      try await dnsVerifyZone(api, zone)
      let ruleID = rule["id"] as? String
      let target =
        path + "/rules" + (catchAll ? "/catch_all" : ruleID.map { "/" + $0.segment } ?? "")
      if catchAll || ruleID != nil {
        guard let latest = try await emailResult(api, "GET", target) as? [String: Any],
          NSDictionary(dictionary: latest).isEqual(to: rule)
        else { throw DeckError.conflict }
      }
      guard
        catchAll
          || (alias.lowercased().hasSuffix("@" + zone.name.lowercased())
            && alias.split(separator: "@").count == 2)
      else {
        throw NSError(
          domain: "CFDeck", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: text("请填写当前域名下的邮箱别名", "Enter an alias in this zone")
          ])
      }
      guard action == "drop" || !destination.isEmpty else {
        throw NSError(
          domain: "CFDeck", code: 1,
          userInfo: [NSLocalizedDescriptionKey: text("请选择目的地址", "Choose a destination")])
      }
      if action == "forward" {
        let verified = try await emailAddresses(api, accountID: api.accountID)
        guard
          verified.contains(where: {
            $0["email"] as? String == destination && $0["verified"] is String
          })
        else { throw DeckError("目的地址尚未验证", "Destination is not verified") }
      }
      var body = rule
      for key in ["id", "tag", "created_at", "modified_at", "created_on", "modified_on"] {
        body.removeValue(forKey: key)
      }
      body["name"] = catchAll ? "Catch-all" : name.isEmpty ? alias : name
      body["enabled"] = enabled
      body["actions"] =
        action == "drop" ? [["type": "drop"]] : [["type": action, "value": [destination]]]
      body["matchers"] =
        catchAll ? [["type": "all"]] : [["type": "literal", "field": "to", "value": alias]]
      let id = rule["id"] as? String
      _ = try await emailResult(api, catchAll || id != nil ? "PUT" : "POST", target, body: body)
      await refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

private func emailEditable(_ rule: [String: Any], catchAll: Bool) -> Bool {
  if rule.isEmpty { return true }
  let known: Set<String> = [
    "id", "tag", "name", "enabled", "priority", "matchers", "actions", "created_at", "modified_at",
    "created_on", "modified_on",
  ]
  guard rule.keys.allSatisfy({ known.contains($0) }),
    let matchers = rule["matchers"] as? [[String: Any]], matchers.count == 1,
    let matcher = matchers.first,
    let actions = rule["actions"] as? [[String: Any]], actions.count == 1,
    let action = actions.first,
    let type = action["type"] as? String, ["forward", "drop", "worker"].contains(type),
    Set(action.keys).isSubset(of: ["type", "value"])
  else { return false }
  if type == "drop" {
    guard action["value"] == nil || (action["value"] as? [String])?.isEmpty == true else {
      return false
    }
  } else {
    guard (action["value"] as? [String])?.count == 1 else { return false }
  }
  if catchAll {
    return matcher["type"] as? String == "all" && Set(matcher.keys).isSubset(of: ["type"])
  }
  return matcher["type"] as? String == "literal" && matcher["field"] as? String == "to"
    && matcher["value"] as? String != nil
    && Set(matcher.keys).isSubset(of: ["type", "field", "value"])
}
private func emailAddresses(_ api: API, accountID: String) async throws -> [[String: Any]] {
  var page = 1
  var result: [[String: Any]] = []
  while true {
    let raw = try await api.request(
      "GET", "/accounts/\(accountID)/email/routing/addresses",
      query: ["page": String(page), "per_page": "50"])
    guard let json = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
      let items = json["result"] as? [[String: Any]]
    else { throw DeckError.unexpected }
    result += items
    let pages = (json["result_info"] as? [String: Any])?["total_pages"] as? Int
    if items.isEmpty || pages.map({ page >= $0 }) == true || (pages == nil && items.count < 50) {
      return result
    }
    page += 1
  }
}
