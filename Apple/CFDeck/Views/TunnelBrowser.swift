import Security
import SwiftUI

struct TNItem: Identifiable {
  let id: String
  let value: [String: Any]
  var name: String {
    value["name"] as? String ?? value["network"] as? String ?? value["hostname"] as? String ?? id
  }
}
private func tunnelStatus(_ raw: String, locale: Locale) -> (String, Color) {
  switch raw {
  case "healthy": return (locale.t("健康", "Healthy"), .green)
  case "degraded": return (locale.t("连接异常", "Degraded"), .orange)
  case "down": return (locale.t("离线", "Offline"), .secondary)
  case "inactive": return (locale.t("尚未连接", "Inactive"), .secondary)
  default: return (raw.isEmpty ? locale.t("状态未知", "Unknown status") : raw, .secondary)
  }
}
struct TNError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}
enum TNJSON {
  static func root(_ data: Data) throws -> [String: Any] {
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw TNError(message: "Invalid response")
    }
    return json
  }
  static func result(_ data: Data) throws -> [String: Any] {
    guard let result = try root(data)["result"] as? [String: Any] else {
      throw TNError(message: "Invalid response")
    }
    return result
  }
  static func data(_ value: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
  }
  static func pretty(_ value: Any) -> String {
    guard
      let raw = try? JSONSerialization.data(
        withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
    else { return "{}" }
    return String(decoding: raw, as: UTF8.self)
  }
  static func equal(_ a: [String: Any], _ b: [String: Any]) -> Bool {
    NSDictionary(dictionary: a).isEqual(to: b)
  }
}
struct TunnelBrowser: View {
  @Environment(Session.self) private var session
  let api: API
  let accountID: String
  @State private var countRevision = 0
  @Environment(\.locale) private var locale
  @State private var rows: [TNItem] = []
  @State private var error: String?
  @State private var busy = false
  @State private var adding = false
  @State private var loaded = false
  @State private var newName = ""
  @State private var query = ""
  private var base: String { "/accounts/\(accountID)" }
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  private var matchingRows: [TNItem] {
    rows.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange) }
      if loaded {
        ListMetricStrip(metrics: [
          (t("隧道", "Tunnels"), rows.count.formatted()),
          (t("健康", "Healthy"), rows.filter { $0.value["status"] as? String == "healthy" }.count.formatted()),
          (t("连接异常", "Degraded"), rows.filter { $0.value["status"] as? String == "degraded" }.count.formatted()),
          (t("离线", "Offline"), rows.filter { $0.value["status"] as? String == "down" }.count.formatted()),
        ])
      }
      Section {
        NavigationLink {
          TNCollection(
            api: api, path: base + "/teamnet/routes", title: t("私网路由", "Private routes"),
            kind: "route")
        } label: {
          NetworkCountLabel(title: t("私网路由", "Private routes"), api: api,
            collection: .routes, revision: countRevision)
        }
        NavigationLink {
          HostnameRoutes(api: api)
        } label: {
          NetworkCountLabel(title: t("私有主机名路由", "Private hostname routes"), api: api,
            collection: .hostnames, revision: countRevision)
        }
        NavigationLink {
          TNCollection(
            api: api, path: base + "/teamnet/virtual_networks",
            title: t("虚拟网络", "Virtual networks"), kind: "network")
        } label: {
          NetworkCountLabel(title: t("虚拟网络", "Virtual networks"), api: api,
            collection: .networks, revision: countRevision)
        }
      }
      Section(t("隧道", "Tunnels")) {
        if busy { ProgressView() }
        ForEach(matchingRows) { row in
          HStack {
            NavigationLink {
              TNDetail(api: api, accountID: accountID, tunnel: row)
            } label: {
              let status = tunnelStatus(row.value["status"] as? String ?? "", locale: locale)
              VStack(alignment: .leading, spacing: 4) {
                Text(row.name).font(.headline)
                if let source = row.value["config_src"] as? String {
                  Text(source == "cloudflare" ? t("远程配置", "Remote configuration") : source)
                    .font(.caption).foregroundStyle(.secondary)
                }
              }
              Spacer()
              if let connections = row.value["connections"] as? [[String: Any]] {
                Text(t("\(connections.count) 个连接", "\(connections.count) connections"))
                  .font(.caption).foregroundStyle(.secondary)
              }
              ListStatus(text: status.0, color: status.1)
            }
            if api.allowWrites {
              ConfirmRowDeletion(name: row.name, resource: t("隧道", "Tunnel")) { typed in
                guard let profile = session.active, profile.accountID == accountID else { throw DeckError.conflict }
                try await TNDetail.deleteTunnel(api: api, accountID: accountID, profile: profile,
                  tunnel: row, expectedName: typed, locale: locale)
                await load()
              }.disabled(busy)
            }
          }
        }
        if loaded && !busy && !query.isEmpty && matchingRows.isEmpty && error == nil {
          ContentUnavailableView.search(text: query)
        }
        if loaded && !busy && rows.isEmpty && error == nil {
          EmptyResource(title: t("没有隧道", "No tunnels"), systemImage: "network") {
            WriteButton(api: api, title: t("添加隧道…", "Add tunnel…"), resume: true) { adding = true }
          }
        }
      }
    }.navigationTitle(t("Cloudflare Tunnel", "Cloudflare Tunnel"))
      .navigationSubtitle(t("连接、主机名与私网路由", "Connections, hostnames and routes")).searchable(
        text: $query
      )
      .refreshable { countRevision += 1; await load() }.task { await load() }
      .toolbar {
        Button(t("刷新", "Refresh"), systemImage: "arrow.clockwise") {
          countRevision += 1
          Task { await load() }
        }.disabled(busy)
        WriteButton(api: api, title: t("添加隧道…", "Add tunnel…"), resume: true) {
          adding = true
        }.disabled(busy)
      }
      .alert(t("新建远程管理隧道", "Create remotely managed tunnel"), isPresented: $adding) {
        TextField(t("名称", "Name"), text: $newName)
        Button(t("创建", "Create")) { Task { await create() } }
        Button(t("取消", "Cancel"), role: .cancel) {}
      }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      rows = try await tnList(api, path: base + "/cfd_tunnel", query: ["is_deleted": "false"])
      loaded = true
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func create() async {
    guard !busy else { return }
    busy = true
    do {
      guard api.allowWrites, !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw TNError(message: t("请输入名称", "Enter a name"))
      }
      _ = try await api.request(
        "POST", base + "/cfd_tunnel",
        body: TNJSON.data(["name": newName, "config_src": "cloudflare"]))
      newName = ""
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
}
func tnList(_ api: API, path: String, query: [String: String] = [:]) async throws -> [TNItem] {
  var items: [TNItem] = []
  var page = 1
  var seen = Set<String>()
  while true {
    var q = query
    q["page"] = String(page)
    q["per_page"] = path == "/zones" ? "50" : "100"
    let root = try TNJSON.root(await api.request("GET", path, query: q))
    guard let rows = root["result"] as? [[String: Any]] else {
      throw TNError(message: "Invalid list response")
    }
    let next = rows.compactMap { row in (row["id"] as? String).map { TNItem(id: $0, value: row) } }
    guard next.count == rows.count, next.allSatisfy({ seen.insert($0.id).inserted }) else {
      throw DeckError(
        "分页响应重复或缺少资源 ID，请刷新",
        "Pagination repeated or returned a resource without an ID. Refresh and try again.")
    }
    items += next
    let info = root["result_info"] as? [String: Any] ?? [:]
    let size = info["per_page"] as? Int ?? (path == "/zones" ? 50 : 100)
    let pages = info["total_pages"] as? Int
    let count = info["total_count"] as? Int
    if rows.isEmpty || pages.map({ page >= $0 }) == true
      || count.map({ page * max(1, size) >= $0 }) == true
      || (pages == nil && count == nil && rows.count < size)
    {
      return items
    }
    page += 1
  }
}
struct TNDetail: View {
  let api: API
  let accountID: String
  let tunnel: TNItem
  @Environment(Session.self) private var session
  private var profile: Account? { session.active.flatMap { $0.accountID == accountID ? $0 : nil } }
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var current: [String: Any] = [:]
  @State private var connections: [[String: Any]] = []
  @State private var name = ""
  @State private var error: String?
  @State private var token: String?
  @State private var deleting = false
  @State private var rotating = false
  @State private var disconnectID: String?
  @State private var showToken = false
  @State private var busy = false
  private var path: String { "/accounts/\(accountID)/cfd_tunnel/\(tunnel.id)" }
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
      Section(t("隧道", "Tunnel")) {
        LabeledContent("ID", value: tunnel.id).font(.caption.monospaced()).textSelection(.enabled)
        if let raw = current["status"] as? String {
          let status = tunnelStatus(raw, locale: locale)
          LabeledContent(t("状态", "Status")) { ListStatus(text: status.0, color: status.1) }
        }
        VStack(alignment: .leading, spacing: 5) {
          Text(t("名称", "Name")).font(.caption).foregroundStyle(.secondary)
          TextField(t("名称", "Name"), text: $name)
        }
        WriteButton(api: api, title: t("保存名称", "Save name"), icon: "checkmark") {
          Task { await rename() }
        }.disabled(busy || current.isEmpty)
      }
      Section(t("部署", "Deployment")) {
        WriteButton(api: api, title: t("显示部署 Token…", "Show deployment token…"), icon: "key") {
          Task { await deploymentToken() }
        }.disabled(busy || current.isEmpty)
        Button(t("轮换部署 Token…", "Rotate deployment token…"), role: .destructive) { rotating = true }
          .disabled(!api.allowWrites)
        if current["config_src"] as? String == "cloudflare" {
          NavigationLink(t("公网主机名与配置", "Public hostnames and configuration")) {
            TNConfiguration(api: api, path: path + "/configurations")
          }
        }
        NavigationLink(t("绑定公网域名…", "Bind a public hostname…")) {
          if let profile, let dns = profile.api(.domains) {
            TNDNSBinding(api: dns, tunnelID: tunnel.id)
          } else if let profile {
            ConfigureAccount(account: profile, feature: "DNS")
          }
        }
        Text(tunnel.id + ".cfargotunnel.com").font(.caption.monospaced()).textSelection(.enabled)
      }
      Section(t("连接器", "Connectors")) {
        ForEach(Array(connections.enumerated()), id: \.offset) { _, value in
          VStack(alignment: .leading) {
            Text(value["client_id"] as? String ?? value["id"] as? String ?? "cloudflared").font(
              .caption.monospaced())
            Text(value["origin_ip"] as? String ?? "").font(.caption)
            if let id = value["client_id"] as? String {
              Button(t("断开此连接器…", "Disconnect connector…"), role: .destructive) {
                disconnectID = id
              }.disabled(!api.allowWrites)
            }
          }
        }
      }
      Section {
        Button(t("删除隧道…", "Delete tunnel…"), role: .destructive) { deleting = true }.disabled(
          !api.allowWrites || busy)
      }
    }.navigationTitle(tunnel.name).task { await load() }.refreshable { await load() }
      .confirmationDialog(
        t("断开此连接器？", "Disconnect this connector?"),
        isPresented: Binding(get: { disconnectID != nil }, set: { if !$0 { disconnectID = nil } })
      ) {
        if let id = disconnectID {
          Button(t("断开", "Disconnect"), role: .destructive) { Task { await disconnect(id) } }
        }
      }
      .alert(t("删除此隧道？", "Delete this tunnel?"), isPresented: $deleting) {
        Button(t("删除", "Delete"), role: .destructive) { Task { await remove() } }
      } message: {
        Text(
          t(
            "将检查活动连接和私网路由，有依赖时不会删除。请先确认 DNS 和 Access 已解除关联",
            "Active connections and private routes block deletion. Remove DNS and Access references first"
          ))
      }
      .alert(t("轮换 Token？", "Rotate token?"), isPresented: $rotating) {
        Button(t("轮换", "Rotate"), role: .destructive) { Task { await rotate() } }
      } message: {
        Text(t("部署此隧道的新连接器需要新 Token", "New connectors will require the new token"))
      }
      .sheet(isPresented: $showToken, onDismiss: { token = nil }) {
        NavigationStack {
          ScrollView {
            Text(token ?? "").font(.body.monospaced()).textSelection(.enabled).padding()
          }
          .navigationTitle(t("部署 Token", "Deployment token")).toolbar {
            Button(t("完成", "Done")) { showToken = false }
          }
        }
      }
  }
  private func load() async {
    do {
      current = try TNJSON.result(await api.request("GET", path))
      guard current["id"] as? String == tunnel.id,
        current["account_tag"] == nil || current["account_tag"] as? String == accountID
      else { throw TNError(message: "Tunnel account did not match") }
      name = current["name"] as? String ?? tunnel.name
      let root = try TNJSON.root(await api.request("GET", path + "/connections"))
      connections = root["result"] as? [[String: Any]] ?? []
    } catch { self.error = error.localizedDescription }
  }
  private func rename() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try TNJSON.result(await api.request("GET", path))
      guard latest["name"] as? String == current["name"] as? String else {
        throw TNError(message: t("名称已被修改，请刷新", "Name changed. Refresh first"))
      }
      _ = try await api.request("PATCH", path, body: TNJSON.data(["name": name]))
      let saved = try TNJSON.result(await api.request("GET", path))
      guard saved["id"] as? String == tunnel.id, saved["name"] as? String == name else {
        throw DeckError("名称已提交，请刷新核对", "Name submitted. Refresh to verify.")
      }
      await load()
    } catch { self.error = error.localizedDescription }
  }
  private func deploymentToken() async {
    do {
      let root = try TNJSON.root(await api.request("GET", path + "/token"))
      guard let value = root["result"] as? String,
        let data = Data(base64Encoded: value),
        let scope = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        scope["a"] as? String == accountID,
        scope["t"] as? String == tunnel.id
      else { throw TNError(message: "Deployment token scope could not be verified") }
      token = value
      showToken = true
    } catch { self.error = error.localizedDescription }
  }
  private func rotate() async {
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try TNJSON.result(await api.request("GET", path))
      guard latest["name"] as? String == current["name"] as? String else {
        throw TNError(message: "Tunnel changed. Refresh first")
      }
      var secret = Data(count: 32)
      let status = secret.withUnsafeMutableBytes { bytes in
        SecRandomCopyBytes(kSecRandomDefault, 32, bytes.baseAddress!)
      }
      guard status == errSecSuccess else {
        throw TNError(message: "Could not generate deployment secret")
      }
      let encoded = secret.base64EncodedString()
      _ = try await api.request("PATCH", path, body: TNJSON.data(["tunnel_secret": encoded]))
      let root = try TNJSON.root(await api.request("GET", path + "/token"))
      guard let value = root["result"] as? String, let raw = Data(base64Encoded: value),
        let scope = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
        scope["a"] as? String == accountID, scope["t"] as? String == tunnel.id,
        scope["s"] as? String == encoded
      else {
        throw TNError(
          message: "Rotation was not confirmed. Check the deployment token before retrying")
      }
      token = value
      showToken = true
    } catch { self.error = error.localizedDescription }
  }
  private func disconnect(_ id: String) async {
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      _ = try await api.request("GET", path + "/connectors/" + id)
      _ = try await api.request("DELETE", path + "/connections", query: ["client_id": id])
      await load()
    } catch { self.error = error.localizedDescription }
  }
  static func deleteTunnel(api: API, accountID: String, profile: Account?, tunnel: TNItem,
    expectedName: String, locale: Locale) async throws {
      let path = "/accounts/\(accountID)/cfd_tunnel/\(tunnel.id.segment)"
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try TNJSON.result(await api.request("GET", path))
      guard latest["id"] as? String == tunnel.id,
        latest["name"] as? String == expectedName,
        latest["deleted_at"] == nil || latest["deleted_at"] is NSNull
      else { throw DeckError.conflict }
      guard latest["status"] as? String != "healthy", latest["status"] as? String != "degraded"
      else { throw TNError(message: locale.t("隧道仍在线", "Tunnel is still active")) }
      let root = try TNJSON.root(await api.request("GET", path + "/connections"))
      guard (root["result"] as? [[String: Any]])?.isEmpty == true else {
        throw TNError(message: locale.t("请先断开连接器", "Disconnect connectors first"))
      }
      let routes = try await tnList(
        api, path: "/accounts/\(accountID)/teamnet/routes",
        query: ["tunnel_id": tunnel.id, "is_deleted": "false"])
      let hostnameRoutes = try await tnList(
        api, path: "/accounts/\(accountID)/zerotrust/routes/hostname",
        query: ["tunnel_id": tunnel.id, "is_deleted": "false"])
      guard routes.isEmpty && hostnameRoutes.isEmpty else {
        throw TNError(message: locale.t("请先移除私网路由", "Remove private routes first"))
      }
      guard let dnsAPI = profile?.api(.domains), let accessAPI = profile?.api(.access) else {
        throw TNError(
          message: locale.t(
            "删除前需要 DNS 和 Access 读取权限来检查关联",
            "Configure DNS and Access read permissions to check dependencies"))
      }
      let zones = try await tnList(dnsAPI, path: "/zones")
      for zone in zones {
        let dns = try await tnList(
          dnsAPI, path: "/zones/\(zone.id)/dns_records",
          query: ["type": "CNAME", "content": tunnel.id + ".cfargotunnel.com"])
        guard dns.isEmpty else {
          throw TNError(message: locale.t("请先移除 DNS 绑定", "Remove DNS bindings first"))
        }
      }
      let apps = try await tnList(accessAPI, path: "/accounts/\(accountID)/access/apps")
      for app in apps {
        if TNJSON.pretty(app.value).contains(tunnel.id) {
          throw TNError(message: locale.t("请先移除 Access 关联", "Remove Access references first"))
        }
      }
      _ = try await api.request("DELETE", path)
      let deleted = try TNJSON.result(await api.request("GET", path))
      guard deleted["deleted_at"] is String else {
        throw TNError(message: locale.t("已提交删除，刷新确认结果", "Deletion submitted. Refresh to confirm."))
      }
  }

  private func remove() async {
    busy = true
    defer { busy = false }
    do {
      guard let expectedName = current["name"] as? String else { throw DeckError.conflict }
      try await Self.deleteTunnel(api: api, accountID: accountID, profile: profile,
        tunnel: tunnel, expectedName: expectedName, locale: locale)
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
struct TNIngressDraft: Identifiable {
  let id = UUID()
  var hostname: String
  var service: String
  var path: String
  var original: [String: Any]
}
struct TNConfiguration: View {
  let api: API
  let path: String
  @Environment(\.locale) private var locale
  @State private var original: [String: Any]?
  @State private var content = "{}"
  @State private var mappings: [TNIngressDraft] = []
  @State private var fallback = "http_status:404"
  @State private var advanced = false
  @State private var error: String?
  @State private var saving = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: api)
      Section {
        Text(
          t(
            "编辑远程配置。保留 originRequest 等现有字段，最后一条 ingress 必须为无 hostname 的兜底规则",
            "Edit the remote configuration, preserving originRequest and other fields. The last ingress rule must be a catch-all"
          )
        ).font(.caption)
        ForEach($mappings) { $mapping in
          VStack(alignment: .leading, spacing: 5) {
            Text(t("公网主机名", "Public hostname")).font(.caption).foregroundStyle(.secondary)
            TextField(t("公网主机名", "Public hostname"), text: $mapping.hostname)
          }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          VStack(alignment: .leading, spacing: 5) {
            Text(t("服务，如 http://localhost:8080", "Service, such as http://localhost:8080")).font(.caption).foregroundStyle(.secondary)
            TextField(
            t("服务，如 http://localhost:8080", "Service, such as http://localhost:8080"),
            text: $mapping.service
          )
          }.textInputAutocapitalization(.never).autocorrectionDisabled()
          VStack(alignment: .leading, spacing: 5) {
            Text(t("路径正则（选填）", "Path expression (optional)")).font(.caption).foregroundStyle(.secondary)
            TextField(t("路径正则（选填）", "Path expression (optional)"), text: $mapping.path)
          }
            .autocorrectionDisabled()
        }.onDelete { mappings.remove(atOffsets: $0) }
        WriteButton(api: api, title: t("添加主机名…", "Add hostname…"), resume: true) {
          mappings.append(
            TNIngressDraft(hostname: "", service: "http://localhost:8080", path: "", original: [:]))
        }.disabled(original == nil || saving)
        VStack(alignment: .leading, spacing: 5) {
          Text(t("兜底服务", "Catch-all service")).font(.caption).foregroundStyle(.secondary)
          TextField(t("兜底服务", "Catch-all service"), text: $fallback)
        }.textInputAutocapitalization(
          .never)
        Toggle(t("高级 JSON", "Advanced JSON"), isOn: $advanced)
          .onChange(of: advanced) { _, enabled in
            if enabled { content = TNJSON.pretty(formConfig()) }
          }
        if advanced { TextEditor(text: $content).font(.body.monospaced()).frame(minHeight: 450) }
      }
      if let error { Text(error).foregroundStyle(.orange) }
    }.navigationTitle(t("远程配置", "Remote configuration"))
      .task { await load() }
      .toolbar {
        WriteButton(api: api, title: t("保存", "Save"), icon: "checkmark") {
          Task { await save() }
        }.disabled(saving || original == nil)
      }
  }
  private func load() async {
    do {
      let result = try TNJSON.result(await api.request("GET", path))
      guard let config = result["config"] as? [String: Any] else {
        throw TNError(message: "No remote config")
      }
      original = config
      content = TNJSON.pretty(config)
      let ingress = config["ingress"] as? [[String: Any]] ?? []
      mappings = ingress.dropLast().map {
        TNIngressDraft(
          hostname: $0["hostname"] as? String ?? "", service: $0["service"] as? String ?? "",
          path: $0["path"] as? String ?? "", original: $0)
      }
      fallback = ingress.last?["service"] as? String ?? "http_status:404"
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func formConfig() -> [String: Any] {
    var result = original ?? [:]
    var rules = mappings.map { draft -> [String: Any] in
      var row = draft.original
      row["hostname"] = draft.hostname
      row["service"] = draft.service
      if draft.path.isEmpty { row.removeValue(forKey: "path") } else { row["path"] = draft.path }
      return row
    }
    var catchAll = ((original?["ingress"] as? [[String: Any]])?.last) ?? [:]
    catchAll.removeValue(forKey: "hostname")
    catchAll.removeValue(forKey: "path")
    catchAll["service"] = fallback
    rules.append(catchAll)
    result["ingress"] = rules
    return result
  }
  private func save() async {
    saving = true
    defer { saving = false }
    do {
      guard api.allowWrites, let original else { throw TNError(message: "Read only") }
      let raw = advanced ? content.data(using: .utf8) : try TNJSON.data(formConfig())
      guard let raw,
        let config = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
        let ingress = config["ingress"] as? [[String: Any]], let last = ingress.last,
        last["hostname"] == nil, last["path"] == nil, last["service"] as? String != nil
      else {
        throw TNError(
          message: t("配置无效或缺少兜底 ingress", "Invalid config or missing catch-all ingress"))
      }
      let latest = try TNJSON.result(await api.request("GET", path))
      guard let existing = latest["config"] as? [String: Any], TNJSON.equal(existing, original)
      else {
        throw TNError(message: t("配置已变化，请返回后重新打开", "Configuration changed. Reopen before editing"))
      }
      _ = try await api.request("PUT", path, body: TNJSON.data(["config": config]))
      await load()
    } catch { self.error = error.localizedDescription }
  }
}
struct TNCollection: View {
  let api: API
  let path: String
  let title: String
  let kind: String
  @Environment(\.locale) private var locale
  @State private var rows: [TNItem] = []
  @State private var editor: TNItem?
  @State private var adding = false
  @State private var loaded = false
  @State private var busy = false
  @State private var deleting: TNItem?
  @State private var error: String?
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange) }
      if loaded {
        ListMetricStrip(metrics: [
          (kind == "network" ? t("虚拟网络", "Virtual networks") : t("私网路由", "Private routes"), rows.count.formatted()),
          (kind == "network" ? t("默认网络", "Default networks") : t("关联隧道", "Linked tunnels"),
            kind == "network"
              ? rows.filter { $0.value["is_default_network"] as? Bool == true }.count.formatted()
              : Set(rows.compactMap { $0.value["tunnel_id"] as? String }).count.formatted()),
        ])
      }
      ForEach(rows) { row in
        HStack {
          Button {
            editor = row
          } label: {
            VStack(alignment: .leading) {
              Text(row.name)
              if let comment = row.value["comment"] as? String, !comment.isEmpty {
                Text(comment).font(.caption).foregroundStyle(.secondary)
              }
              if kind == "network", row.value["is_default_network"] as? Bool == true {
                ListStatus(text: t("默认网络", "Default network"), color: .blue)
              } else if let tunnel = row.value["tunnel_name"] as? String {
                Text(tunnel).font(.caption).foregroundStyle(.secondary)
              }
            }
          }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
          if api.allowWrites { RowTrash(name: row.name) { deleting = row }.disabled(busy) }
        }.swipeActions {
          Button(t("删除", "Delete"), role: .destructive) { deleting = row }.disabled(
            !api.allowWrites || busy)
        }.contextMenu {
          Button(t("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
            deleting = row
          }.disabled(!api.allowWrites || busy)
        }
      }
      if busy { ProgressView() }
      if loaded && !busy && rows.isEmpty && error == nil {
        EmptyResource(
          title: t("暂无资源", "No resources"), systemImage: "point.3.connected.trianglepath.dotted"
        ) {
          WriteButton(api: api, title: t("添加…", "Add…"), resume: true) { adding = true }
        }
      }
    }.navigationTitle(title).task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: t("添加…", "Add…"), resume: true) {
          adding = true
        }.disabled(busy)
      }
      .sheet(item: $editor) { row in
        NavigationStack {
          TNObjectEditor(api: api, path: path, kind: kind, original: row) { Task { await load() } }
        }
      }
      .sheet(isPresented: $adding) {
        NavigationStack {
          TNObjectEditor(api: api, path: path, kind: kind, original: nil) { Task { await load() } }
        }
      }
      .confirmationDialog(
        t("删除资源？", "Delete resource?"),
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
      ) {
        if let deleting {
          Button(deleting.name, role: .destructive) { Task { await remove(deleting) } }
        }
      }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      rows = try await tnList(api, path: path, query: ["is_deleted": "false"])
      loaded = true
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func remove(_ row: TNItem) async {
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try TNJSON.result(await api.request("GET", path + "/" + row.id))
      guard
        TunnelRevision.matches(
          try JSON(data: TNJSON.data(latest)), try JSON(data: TNJSON.data(row.value)),
          network: kind == "network")
      else {
        throw TNError(message: t("资源已变化，请刷新", "Resource changed. Refresh first"))
      }
      if kind == "network" {
        guard latest["is_default_network"] as? Bool != true else {
          throw TNError(message: t("不能删除默认网络", "Cannot delete the default network"))
        }
        let base = path.replacingOccurrences(of: "/virtual_networks", with: "/routes")
        let dependencies = try await tnList(
          api, path: base, query: ["virtual_network_id": row.id, "is_deleted": "false"])
        guard dependencies.isEmpty else {
          throw TNError(message: t("网络仍有路由", "Network has routes"))
        }
      }
      _ = try await api.request("DELETE", path + "/" + row.id)
      await load()
    } catch { self.error = error.localizedDescription }
  }
}
struct TNObjectEditor: View {
  let api: API
  let path: String
  let kind: String
  let original: TNItem?
  let changed: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var value = "{}"
  @State private var fieldName = ""
  @State private var fieldComment = ""
  @State private var destination = ""
  @State private var networkID = ""
  @State private var isDefault = false
  @State private var snapshot: [String: Any]?
  @State private var advanced = false
  @State private var error: String?
  @State private var busy = false
  @State private var submitted = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  private var keys: [String] {
    kind == "network"
      ? ["name", "comment", "is_default_network"]
      : ["network", "tunnel_id", "comment", "virtual_network_id"]
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: api)
      if kind == "network" {
        VStack(alignment: .leading, spacing: 5) {
          Text(t("网络名称", "Network name")).font(.caption).foregroundStyle(.secondary)
          TextField(t("网络名称", "Network name"), text: $fieldName)
        }
        Toggle(t("设为默认网络", "Set as default network"), isOn: $isDefault)
      } else {
        VStack(alignment: .leading, spacing: 5) {
          Text(t("网段，如 10.0.0.0/24", "Network, such as 10.0.0.0/24")).font(.caption).foregroundStyle(.secondary)
          TextField(t("网段，如 10.0.0.0/24", "Network, such as 10.0.0.0/24"), text: $fieldName)
        }
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        VStack(alignment: .leading, spacing: 5) {
          Text(t("目标隧道 ID", "Destination tunnel ID")).font(.caption).foregroundStyle(.secondary)
          TextField(t("目标隧道 ID", "Destination tunnel ID"), text: $destination)
        }
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        VStack(alignment: .leading, spacing: 5) {
          Text(t("虚拟网络 ID（选填）", "Virtual network ID (optional)")).font(.caption).foregroundStyle(.secondary)
          TextField(t("虚拟网络 ID（选填）", "Virtual network ID (optional)"), text: $networkID)
        }
          .textInputAutocapitalization(.never).autocorrectionDisabled()
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(t("备注", "Comment")).font(.caption).foregroundStyle(.secondary)
        TextField(t("备注", "Comment"), text: $fieldComment, axis: .vertical)
      }
      Toggle(t("高级 JSON", "Advanced JSON"), isOn: $advanced)
        .onChange(of: advanced) { _, new in if new { value = TNJSON.pretty(fields()) } }
      if advanced {
        Text(t("JSON 字段", "JSON fields") + " · " + keys.joined(separator: ", ")).font(.caption)
        TextEditor(text: $value).font(.body.monospaced()).frame(minHeight: 350)
      }
      if let error { Text(error).foregroundStyle(.orange) }
    }.navigationTitle(t(original == nil ? "添加" : "编辑", original == nil ? "Add" : "Edit"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(t("取消", "Cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(t("保存", "Save")) { Task { await save() } }.disabled(busy || submitted || !api.allowWrites)
        }
      }.task { await load() }
  }
  private func load() async {
    guard let original else { return }
    busy = true
    defer { busy = false }
    do {
      let latest = try TNJSON.result(await api.request("GET", path + "/" + original.id.segment))
      guard
        TunnelRevision.matches(
          try JSON(data: TNJSON.data(latest)), try JSON(data: TNJSON.data(original.value)),
          network: kind == "network")
      else { throw DeckError.conflict }
      snapshot = latest
      value = TNJSON.pretty(latest.filter { keys.contains($0.key) })
      fieldName = latest[kind == "network" ? "name" : "network"] as? String ?? ""
      fieldComment = latest["comment"] as? String ?? ""
      destination = latest["tunnel_id"] as? String ?? ""
      networkID = latest["virtual_network_id"] as? String ?? ""
      isDefault = latest["is_default_network"] as? Bool ?? false
    } catch { self.error = error.localizedDescription }
  }
  private func fields() -> [String: Any] {
    var object: [String: Any] = ["comment": fieldComment]
    if kind == "network" {
      object["name"] = fieldName
      object["is_default_network"] = isDefault
    } else {
      object["network"] = fieldName
      object["tunnel_id"] = destination
      object["virtual_network_id"] = networkID
    }
    return object
  }
  private func save() async {
    busy = true
    defer { busy = false }
    do {
      let raw = advanced ? value.data(using: .utf8) : try TNJSON.data(fields())
      guard api.allowWrites, let raw,
        let object = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
        Set(object.keys).isSubset(of: Set(keys))
      else { throw TNError(message: "Invalid input") }
      if original != nil && snapshot == nil {
        throw DeckError("请重新打开资源后保存", "Reopen this resource before saving.")
      }
      let expected = try snapshot.map { try JSON(data: TNJSON.data($0)) }
      let (_, verified) = try await TunnelObjectChange.save(
        api: api, path: path, network: kind == "network", original: expected,
        input: JSON(data: raw))
      submitted = true
      changed()
      guard verified else {
        throw DeckError("变更已提交，请刷新核对后再编辑", "Change submitted. Refresh to verify before editing again.")
      }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

struct TNDNSBinding: View {
  let api: API
  let tunnelID: String
  @Environment(\.locale) private var locale
  @State private var zones: [TNItem] = []
  @State private var zoneID = ""
  @State private var hostname = ""
  @State private var message: String?
  @State private var busy = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: api)
      Picker(t("域名", "Domain"), selection: $zoneID) {
        Text(t("选择域名", "Choose domain")).tag("")
        ForEach(zones) { Text($0.name).tag($0.id) }
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(t("主机名", "Hostname")).font(.caption).foregroundStyle(.secondary)
        TextField(t("主机名", "Hostname"), text: $hostname)
      }.textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Text(tunnelID + ".cfargotunnel.com").font(.caption.monospaced()).textSelection(.enabled)
      Text(
        t(
          "仅创建新的代理 CNAME，不覆盖已有记录。请另行配置隧道 ingress",
          "Creates a new proxied CNAME without overwriting records. Configure tunnel ingress separately"
        )
      ).font(.caption)
      Button(t("创建绑定", "Create binding")) { Task { await bind() } }.disabled(
        zoneID.isEmpty || hostname.isEmpty || busy || !api.allowWrites)
      if let message { Text(message).foregroundStyle(.orange) }
    }.navigationTitle(t("绑定公网域名", "Bind public hostname"))
      .task {
        do { zones = try await tnList(api, path: "/zones") } catch {
          message = error.localizedDescription
        }
      }
  }
  private func bind() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites, let zone = zones.first(where: { $0.id == zoneID }) else {
        throw TNError(message: "Select a zone")
      }
      try await dnsVerifyZone(api, Zone(id: zone.id, name: zone.name, status: nil))
      let name = try DNSRules.owner(hostname, zone: zone.name)
      let existing = try await tnList(
        api, path: "/zones/\(zone.id)/dns_records", query: ["name": name])
      guard existing.isEmpty else {
        throw TNError(
          message: t(
            "此名称已有 DNS 记录，请在 DNS 中编辑", "DNS records already exist at this name. Edit them in DNS"))
      }
      _ = try await api.request(
        "POST", "/zones/\(zone.id)/dns_records",
        body: TNJSON.data([
          "type": "CNAME", "name": name, "content": tunnelID + ".cfargotunnel.com", "proxied": true,
          "ttl": 1,
        ]))
      message = t("已创建 DNS 绑定", "DNS binding created")
    } catch { message = error.localizedDescription }
  }
}
