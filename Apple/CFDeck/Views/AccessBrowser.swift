import SwiftUI

struct AccessBrowser: View {
  let api: API
  let accountID: String
  @State private var countRevision = 0
  @Environment(\.locale) private var locale
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      NavigationLink {
        ACCollection(
          api: api, path: "/accounts/\(accountID)/access/apps", kind: "app",
          title: t("自托管应用", "Self-hosted applications"))
      } label: {
        NetworkCountLabel(title: t("自托管应用", "Self-hosted applications"), api: api,
          collection: .apps, revision: countRevision)
      }
      NavigationLink {
        AccessServiceTokens(api: api)
      } label: {
        NetworkCountLabel(title: t("服务令牌", "Service tokens"), api: api,
          collection: .tokens, revision: countRevision)
      }
      NavigationLink {
        ACCollection(
          api: api, path: "/accounts/\(accountID)/access/policies", kind: "reusable",
          title: t("可复用策略", "Reusable policies"))
      } label: {
        NetworkCountLabel(title: t("可复用策略", "Reusable policies"), api: api,
          collection: .policies, revision: countRevision)
      }
    }.navigationTitle("Cloudflare Access")
      .navigationSubtitle(t("应用访问策略", "Application access policies"))
      .refreshable { countRevision += 1 }
      .toolbar {
        Button(t("刷新", "Refresh"), systemImage: "arrow.clockwise") { countRevision += 1 }
      }
  }
}
struct ACCollection: View {
  let api: API
  let path: String
  let kind: String
  let title: String
  @Environment(\.locale) private var locale
  @State private var rows: [TNItem] = []
  @State private var editor: TNItem?
  @State private var adding = false
  @State private var loaded = false
  @State private var busy = false
  @State private var error: String?
  @State private var removing: TNItem?
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange) }
      if loaded && kind != "app" && !rows.isEmpty {
        ListMetricStrip(metrics: [
          (kind == "app" ? t("应用", "Applications") : t("策略", "Policies"), rows.count.formatted()),
        ] + (kind == "app" ? [] : [
          (t("允许", "Allow"), rows.filter { $0.value["decision"] as? String == "allow" }.count.formatted()),
          (t("拒绝", "Deny"), rows.filter { $0.value["decision"] as? String == "deny" }.count.formatted()),
        ]))
      }
      ForEach(rows) { row in
        HStack {
          NavigationLink {
            if kind == "app" {
              ACAppDetail(api: api, path: path + "/" + row.id, app: row) { Task { await load() } }
            } else {
              ACEditor(api: api, path: path, kind: kind, original: row) { Task { await load() } }
            }
          } label: {
            VStack(alignment: .leading) {
              Text(row.name).font(.headline)
              if let type = row.value["type"] as? String {
                let label = type == "self_hosted" ? t("自托管", "Self-hosted") : type
                let duration = row.value["session_duration"] as? String
                Text([label, duration.map { t("会话 ", "Session ") + $0 }].compactMap { $0 }.joined(separator: " · "))
                  .font(.caption).foregroundStyle(.secondary)
              }
              if let domain = row.value["domain"] as? String, !domain.isEmpty {
                Text(domain).font(.caption).foregroundStyle(.secondary).lineLimit(2)
              }
              if let decision = row.value["decision"] as? String {
                let name = ["allow": t("允许", "Allow"), "deny": t("拒绝", "Deny"),
                  "bypass": t("绕过认证", "Bypass"), "non_identity": t("服务认证", "Service authentication")][decision] ?? decision
                ListStatus(text: name, color: decision == "deny" ? .orange : .secondary)
              }
              if let count = row.value["app_count"] as? Int {
                Text(t("\(count) 个应用绑定", "\(count) application links"))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
          if api.allowWrites { RowTrash(name: row.name) { removing = row }.disabled(busy) }
        }.swipeActions {
          Button(t("删除…", "Delete…"), role: .destructive) { removing = row }.disabled(
            !api.allowWrites || busy)
        }.contextMenu {
          Button(t("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
            removing = row
          }.disabled(!api.allowWrites || busy)
        }
      }
      if busy { ProgressView() }
      if loaded && !busy && rows.isEmpty && error == nil {
        EmptyResource(title: t("暂无资源", "No resources"), systemImage: "lock.shield") {
          WriteButton(api: api, title: t("添加…", "Add…"), resume: true) { adding = true }
        }
      }
    }.navigationTitle(title).task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: t("添加…", "Add…"), resume: true) {
          adding = true
        }.disabled(busy)
      }
      .sheet(isPresented: $adding) {
        NavigationStack {
          ACEditor(api: api, path: path, kind: kind, original: nil) { Task { await load() } }
        }
      }
      .confirmationDialog(
        t("删除此资源？", "Delete resource?"),
        isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
      ) {
        if let removing {
          Button(removing.name, role: .destructive) { Task { await remove(removing) } }
        }
      }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let all = try await tnList(api, path: path)
      rows = kind == "app" ? all.filter { $0.value["type"] as? String == "self_hosted" } : all
      loaded = true
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func remove(_ row: TNItem) async {
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try TNJSON.result(await api.request("GET", path + "/" + row.id))
      // A list row can omit fields, so verify all values from the review.
      for (key, value) in row.value {
        guard TNJSON.equal(["value": latest[key] ?? NSNull()], ["value": value]) else {
          throw TNError(message: t("资源已变化，请刷新", "Resource changed. Refresh first"))
        }
      }
      if kind == "scoped", latest["reusable"] as? Bool == true {
        throw TNError(message: "Detach shared policies using Policy links and order")
      }
      if kind == "reusable" {
        guard latest["app_count"] as? Int == 0 else {
          throw TNError(
            message: t("策略仍在使用，先解除应用绑定", "Policy is still used. Detach it from applications first"))
        }
      }
      _ = try await api.request("DELETE", path + "/" + row.id)
      await load()
    } catch { self.error = error.localizedDescription }
  }
}
struct ACAppDetail: View {
  let api: API
  let path: String
  let app: TNItem
  let changed: () -> Void
  @State private var current: TNItem?
  @State private var error: String?
  @Environment(\.locale) private var locale
  @State private var editing = false
  @State private var links = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      Section {
        Button(t("应用设置…", "Application settings…")) { editing = true }
        Button(t("绑定策略与顺序…", "Policy links and order…")) { links = true }
      }
      NavigationLink(t("应用专用策略", "Application policies")) {
        ACCollection(
          api: api, path: path + "/policies", kind: "scoped",
          title: t("应用专用策略", "Application policies"))
      }
      if let error { Text(error).foregroundStyle(.orange) }
    }.navigationTitle((current ?? app).name)
      .task { await refresh() }
      .sheet(isPresented: $editing, onDismiss: { Task { await refresh() } }) {
        NavigationStack {
          ACEditor(
            api: api, path: String(path.prefix(upTo: path.lastIndex(of: "/")!)), kind: "app",
            original: current ?? app
          ) { changed() }
        }
      }
      .sheet(isPresented: $links, onDismiss: { Task { await refresh(); changed() } }) {
        NavigationStack { ACPolicyLinks(api: api, path: path) }
      }
  }
  private func refresh() async {
    do {
      let saved = try TNJSON.result(await api.request("GET", path))
      guard saved["id"] as? String == app.id else { throw DeckError.conflict }
      current = TNItem(id: app.id, value: saved)
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}
struct ACEditor: View {
  let api: API
  let path: String
  let kind: String
  let original: TNItem?
  let changed: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var snapshot: [String: Any]?
  @State private var policyDetails: [[String: Any]]?
  @State private var name = ""
  @State private var hostname = ""
  @State private var session = "24h"
  @State private var decision = "allow"
  @State private var precedence = 1
  @State private var includes = "[]"
  @State private var excludes = "[]"
  @State private var requires = "[]"
  @State private var email = ""
  @State private var advanced = false
  @State private var json = "{}"
  @State private var busy = false
  @State private var submitted = false
  @State private var error: String?
  @State private var confirm = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: api)
      VStack(alignment: .leading, spacing: 5) {
        Text(kind == "app" ? t("应用名称", "Application name") : t("策略名称", "Policy name")).font(.caption).foregroundStyle(.secondary)
        TextField(
        kind == "app" ? t("应用名称", "Application name") : t("策略名称", "Policy name"), text: $name)
      }
      if kind == "app" {
        VStack(alignment: .leading, spacing: 5) {
          Text(t("公网域名", "Public hostname")).font(.caption).foregroundStyle(.secondary)
          TextField(t("公网域名", "Public hostname"), text: $hostname)
        }.textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        VStack(alignment: .leading, spacing: 5) {
          Text(t("会话时长，如 24h", "Session duration, such as 24h")).font(.caption).foregroundStyle(.secondary)
          TextField(t("会话时长，如 24h", "Session duration, such as 24h"), text: $session)
        }
      } else {
        Picker(t("决策", "Decision"), selection: $decision) {
          Text(t("允许", "Allow")).tag("allow")
          Text(t("拒绝", "Deny")).tag("deny")
          Text(t("绕过", "Bypass")).tag("bypass")
          Text(t("服务令牌认证", "Service authentication")).tag("non_identity")
        }
        if kind == "scoped" {
          VStack(alignment: .leading, spacing: 5) {
            Text(t("优先级（正整数）", "Precedence (positive integer)")).font(.caption).foregroundStyle(.secondary)
            TextField(
            t("优先级（正整数）", "Precedence (positive integer)"), value: $precedence, format: .number)
          }
        }
        Section(t("允许条件", "Include conditions")) {
          VStack(alignment: .leading, spacing: 5) {
            Text(t("邮箱地址", "Email address")).font(.caption).foregroundStyle(.secondary)
            TextField(t("邮箱地址", "Email address"), text: $email)
          }.textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Button(t("添加邮箱条件", "Add email condition")) {
            do {
              var current = try array(includes)
              guard email.contains("@") else {
                throw TNError(message: t("邮箱地址无效", "Invalid email"))
              }
              current.append(["email": ["email": email]])
              includes = TNJSON.pretty(current)
              email = ""
            } catch { self.error = error.localizedDescription }
          }
          Text(includes).font(.caption.monospaced()).textSelection(.enabled)
        }
        DisclosureGroup(t("其他条件 JSON", "Other condition JSON")) {
          Text(t("符合任一条件（include）", "Include any condition")).font(.caption)
          TextEditor(text: $includes).font(.caption.monospaced()).frame(minHeight: 100)
          Text(t("排除条件（exclude）", "Exclude conditions")).font(.caption)
          TextEditor(text: $excludes).font(.caption.monospaced()).frame(minHeight: 90)
          Text(t("必须满足（require）", "Require all conditions")).font(.caption)
          TextEditor(text: $requires).font(.caption.monospaced()).frame(minHeight: 90)
        }
      }
      Toggle(t("高级配置 JSON", "Advanced configuration JSON"), isOn: $advanced).onChange(of: advanced)
      { _, value in
        if value {
          do { json = TNJSON.pretty(try payload()) } catch {
            self.error = error.localizedDescription
          }
        }
      }
      if advanced { TextEditor(text: $json).font(.caption.monospaced()).frame(minHeight: 280) }
      if let error { Text(error).foregroundStyle(.orange) }
    }.navigationTitle(t(original == nil ? "添加" : "编辑", original == nil ? "Add" : "Edit"))
      .task { await load() }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(t("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          WriteButton(api: api, title: t("保存…", "Save…"), icon: "checkmark") { confirm = true }
            .disabled(busy || submitted)
        }
      }.confirmationDialog(t("保存 Access 更改？", "Save Access changes?"), isPresented: $confirm) {
        Button(t("保存", "Save")) { Task { await save() } }
      } message: {
        Text(t("策略更改会影响应用访问权限", "Policy changes affect access to the application"))
      }
  }
  private func array(_ text: String) throws -> [[String: Any]] {
    guard let raw = text.data(using: .utf8),
      let rows = try JSONSerialization.jsonObject(with: raw) as? [[String: Any]]
    else { throw TNError(message: "Conditions must be JSON arrays") }
    return rows
  }
  private func payload() throws -> [String: Any] {
    var result = try ACFields.writable(snapshot ?? [:], app: kind == "app")
    result["name"] = name
    guard !name.isEmpty else { throw TNError(message: t("请输入名称", "Enter a name")) }
    if kind == "app" {
      if result["policies"] != nil {
        guard let policies = policyDetails else {
          throw TNError(message: "Could not verify embedded policies")
        }
        result["policies"] = try policies.enumerated().map { index, row -> [String: Any] in
          guard let id = row["id"] as? String else {
            throw TNError(message: "Policy identity missing")
          }
          guard let reusable = row["reusable"] as? Bool else {
            throw TNError(message: "Could not determine policy ownership")
          }
          if reusable { return ["id": id, "precedence": row["precedence"] as? Int ?? index + 1] }
          var clean = try ACFields.writable(row, app: false)
          clean["id"] = id
          clean["precedence"] = row["precedence"] as? Int ?? index + 1
          return clean
        }
      }
      result["type"] = "self_hosted"
      result["domain"] = hostname
      result["session_duration"] = session
      // Editing a public domain updates its explicit destinations as well.
      if let destinations = result["destinations"] as? [[String: Any]],
        hostname != snapshot?["domain"] as? String
      {
        guard destinations.count == 1, destinations[0]["type"] as? String == "public" else {
          throw TNError(message: "Use Advanced JSON to preserve multiple or private destinations")
        }
        var destination = destinations[0]
        destination["uri"] = hostname
        result["destinations"] = [destination]
      }
    } else {
      let rules = try array(includes)
      guard !rules.isEmpty else {
        throw TNError(message: t("至少添加一项允许条件", "Add at least one include condition"))
      }
      result["decision"] = decision
      result["include"] = rules
      result["exclude"] = try array(excludes)
      result["require"] = try array(requires)
      if kind == "scoped" {
        guard precedence > 0 else { throw TNError(message: "Precedence must be positive") }
        result["precedence"] = precedence
      }
    }
    return result
  }
  private func load() async {
    guard let original else { return }
    do {
      let row = try TNJSON.result(await api.request("GET", path + "/" + original.id))
      if kind == "scoped", row["reusable"] as? Bool == true {
        throw TNError(message: t("请在可复用策略中编辑", "Edit this policy under Reusable policies"))
      }
      if kind == "app" {
        guard let embedded = row["policies"] as? [[String: Any]] else {
          throw TNError(message: "Could not verify policy list")
        }
        var details: [[String: Any]] = []
        for policy in embedded {
          guard let id = policy["id"] as? String else {
            throw TNError(message: "Missing policy identity")
          }
          var detail = try TNJSON.result(
            await api.request("GET", path + "/" + original.id + "/policies/" + id))
          detail["precedence"] = policy["precedence"] ?? detail["precedence"]
          details.append(detail)
        }
        policyDetails = details
      }
      snapshot = row
      name = row["name"] as? String ?? original.name
      hostname = row["domain"] as? String ?? ""
      session = row["session_duration"] as? String ?? "24h"
      decision = row["decision"] as? String ?? "allow"
      precedence = row["precedence"] as? Int ?? 1
      includes = TNJSON.pretty(row["include"] as? [[String: Any]] ?? [])
      excludes = TNJSON.pretty(row["exclude"] as? [[String: Any]] ?? [])
      requires = TNJSON.pretty(row["require"] as? [[String: Any]] ?? [])
    } catch { self.error = error.localizedDescription }
  }
  private func save() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let body: Data
      if advanced {
        guard let raw = json.data(using: .utf8),
          let object = try JSONSerialization.jsonObject(with: raw) as? [String: Any]
        else { throw TNError(message: "Invalid JSON") }
        body = try TNJSON.data(object)
      } else {
        body = try TNJSON.data(payload())
      }
      if let original {
        guard let snapshot else { throw TNError(message: "Reload resource before editing") }
        let latest = try TNJSON.result(await api.request("GET", path + "/" + original.id))
        guard TNJSON.equal(latest, snapshot) else {
          throw TNError(message: t("资源已变化，请重新打开", "Resource changed. Reopen before editing"))
        }
        if kind == "app", let policyDetails {
          for detail in policyDetails {
            guard let id = detail["id"] as? String else {
              throw TNError(message: "Missing policy identity")
            }
            var current = try TNJSON.result(
              await api.request("GET", path + "/" + original.id + "/policies/" + id))
            current["precedence"] = detail["precedence"]
            guard TNJSON.equal(current, detail) else {
              throw TNError(message: "Policy changed. Reopen application")
            }
          }
        }
      }
      let response = try await api.request(
        original == nil ? "POST" : "PUT", path + (original.map { "/" + $0.id } ?? ""), body: body)
      submitted = true
      let saved = try TNJSON.result(response)
      changed()
      guard let id = saved["id"] as? String, !id.isEmpty else {
        throw DeckError("变更已提交，请刷新核对", "Change submitted. Refresh to verify.")
      }
      do {
        let current = try await api.json("GET", path + "/" + id.segment)
        guard AccessReadback.contains(current, expected: try JSON(data: body)) else {
          throw DeckError.unexpected
        }
      } catch {
        throw DeckError("变更已提交，请刷新核对后再编辑", "Change submitted. Refresh to verify before editing again.")
      }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
struct ACPolicyLinks: View {
  let api: API
  let path: String
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var app: [String: Any]?
  @State private var links: [TNItem] = []
  @State private var available: [TNItem] = []
  @State private var error: String?
  @State private var busy = false
  @State private var confirm = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange) }
      Section(t("执行顺序", "Execution order")) {
        ForEach(links) { row in
          HStack {
            Text(row.name)
            Spacer()
            if row.value["reusable"] as? Bool != false {
              Button {
                links.removeAll { $0.id == row.id }
              } label: {
                Image(systemName: "minus.circle")
              }.buttonStyle(.borderless)
            }
          }
        }.onMove { links.move(fromOffsets: $0, toOffset: $1) }
      }
      Section(t("可复用策略", "Reusable policies")) {
        ForEach(available.filter { candidate in !links.contains { $0.id == candidate.id } }) {
          row in
          Button {
            links.append(row)
          } label: {
            Label(row.name, systemImage: "plus.circle")
          }
        }
      }
    }.navigationTitle(t("策略绑定与顺序", "Policy links and order")).task { await load() }
      .toolbar {
        ToolbarItem(placement: .primaryAction) { EditButton() }
        ToolbarItem(placement: .confirmationAction) {
          Button(t("保存…", "Save…")) { confirm = true }.disabled(
            busy || !api.allowWrites || app == nil)
        }
      }
      .confirmationDialog(t("更新应用策略？", "Update application policies?"), isPresented: $confirm) {
        Button(t("保存", "Save")) { Task { await save() } }
      } message: {
        Text(t("将按显示的顺序应用策略", "Policies will use the displayed order"))
      }
  }
  private func load() async {
    do {
      let current = try TNJSON.result(await api.request("GET", path))
      guard let policies = current["policies"] as? [[String: Any]] else {
        throw TNError(message: "Could not read policy order")
      }
      app = current
      var hydrated: [TNItem] = []
      for value in policies {
        guard let id = value["id"] as? String else {
          throw TNError(message: "Missing policy identity")
        }
        var detail = try TNJSON.result(await api.request("GET", path + "/policies/" + id))
        guard detail["reusable"] as? Bool != nil else {
          throw TNError(message: "Unknown policy ownership")
        }
        detail["precedence"] = value["precedence"] ?? detail["precedence"]
        hydrated.append(TNItem(id: id, value: detail))
      }
      links = hydrated.sorted {
        ($0.value["precedence"] as? Int ?? 1) < ($1.value["precedence"] as? Int ?? 1)
      }
      let base = path.components(separatedBy: "/access/apps/")[0]
      available = try await tnList(api, path: base + "/access/policies")
    } catch { self.error = error.localizedDescription }
  }
  private func save() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites, let app else { throw TNError(message: "Read only") }
      let current = try TNJSON.result(await api.request("GET", path))
      guard TNJSON.equal(current, app) else {
        throw TNError(message: t("应用已变化，请重新打开", "Application changed. Reopen before editing"))
      }
      for row in links where row.value["reusable"] as? Bool == false {
        var detail = try TNJSON.result(await api.request("GET", path + "/policies/" + row.id))
        detail["precedence"] = row.value["precedence"]
        guard TNJSON.equal(detail, row.value) else {
          throw TNError(message: "Application policy changed. Reopen before saving")
        }
      }
      var body = current
      body = try ACFields.writable(body, app: true)
      let scoped = links.filter { $0.value["reusable"] as? Bool == false }
      let shared = links.filter { $0.value["reusable"] as? Bool != false }
      guard scoped.isEmpty || shared.isEmpty else {
        throw TNError(
          message: t(
            "可复用策略与应用专用策略不能混用，请先统一策略类型",
            "Reusable and application-specific policies cannot be mixed. Use one policy type."))
      }
      body["policies"] = try links.enumerated().map { index, row -> [String: Any] in
        if row.value["reusable"] as? Bool != false {
          return ["id": row.id, "precedence": index + 1]
        }
        var policy = try ACFields.writable(row.value, app: false)
        policy["id"] = row.id
        policy["precedence"] = index + 1
        return policy
      }
      _ = try await api.request("PUT", path, body: TNJSON.data(body))
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

// Request allowlists come from Cloudflare OpenAPI. Unknown non-null fields block mutation.
enum ACFields {
  static let app: Set<String> = [
    "allow_authenticate_via_warp", "allow_iframe", "allowed_idps", "app_launcher_logo_url",
    "app_launcher_visible", "assertion_alg", "auto_redirect_to_identity", "bg_color",
    "cors_headers", "custom_deny_message", "custom_deny_url", "custom_non_identity_deny_url",
    "custom_pages", "destinations", "domain", "eager_redirect_cookie_setting",
    "enable_binding_cookie", "footer_links", "header_bg_color", "http_only_cookie_attribute",
    "landing_page_design", "logo_url", "mfa_config", "name", "oauth_configuration",
    "options_preflight_bypass", "path_cookie_attribute", "policies",
    "read_service_tokens_from_header", "saas_app", "same_site_cookie_attribute", "scim_config",
    "self_hosted_domains", "service_auth_401_redirect", "session_duration",
    "skip_app_launcher_login_page", "skip_interstitial", "tags", "target_criteria", "type",
    "use_clientless_isolation_app_launcher_url", "user_populations",
  ]
  static let policy: Set<String> = [
    "approval_groups", "approval_required", "connection_rules", "decision", "exclude", "include",
    "isolation_required", "mfa_config", "name", "policy_resolution_account_id",
    "purpose_justification_prompt", "purpose_justification_required", "require", "session_duration",
  ]
  static func writable(_ value: [String: Any], app: Bool) throws -> [String: Any] {
    let allowed = app ? Self.app : Self.policy.union(["precedence"])
    let metadata: Set<String> = [
      "id", "uid", "aud", "created_at", "updated_at", "app_count", "reusable", "account_id",
    ]
    let unknown = value.keys.filter {
      !allowed.contains($0) && !metadata.contains($0) && !(value[$0] is NSNull)
    }
    guard unknown.isEmpty else {
      throw TNError(message: "Unsupported fields: " + unknown.sorted().joined(separator: ", "))
    }
    return value.filter { allowed.contains($0.key) && !($0.value is NSNull) }
  }
}
