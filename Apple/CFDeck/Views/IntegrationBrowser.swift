import SwiftUI

private struct IntegrationAction: Identifiable {
  let id = UUID()
  let title: String
  let method: String
  let path: String
  let fields: [(String, String)]
  var purpose = ""
  var owningResource: String? = nil
  var selectedName = ""
}
struct IntegrationBrowser: View {
  let api: API
  let kind: String
  let resource: String
  @State private var rows: [[String: Any]] = []
  @State private var section = ""
  @State private var loaded = false
  @State private var requestID = UUID()
  @State private var busy = false
  @State private var error: String?
  @State private var selected: IntegrationAction?
  @State private var inspecting: String?
  @State private var page = 1
  @State private var after: [String] = []
  @State private var more = false
  @Environment(\.locale) private var locale
  private var language: String { locale.identifier }
  private func text(_ zh: String, _ en: String) -> String { language.hasPrefix("en") ? en : zh }
  private var name: String {
    [
      "tailscale": "Tailscale", "headscale": "Headscale", "pangolin": "Pangolin",
      "resend": "Resend",
    ][kind] ?? kind
  }
  private var scopes: [(String, String)] {
    switch kind {
    case "tailscale", "headscale": return [("devices", text("设备", "Devices"))]
    case "pangolin":
      return [
        ("public-resources", text("公共资源", "Public resources")), ("sites", text("站点", "Sites")),
        ("private-resources", text("私有资源", "Private resources")),
        ("domains", text("域名", "Domains")),
      ]
    default:
      return [
        ("emails", text("邮件", "Emails")), ("usage", text("额度", "Usage")),
        ("logs", text("请求日志", "Request logs")),
      ]
    }
  }
  private var active: String { section.isEmpty ? scopes[0].0 : section }
  private var endpoint: String {
    if kind == "tailscale" {
      return "/tailnet/\(escaped(resource.isEmpty ? "-" : resource))/devices"
    }
    if kind == "headscale" { return "/node" }
    if kind == "pangolin" { return "/org/\(escaped(resource))/\(active)" }
    return "/" + active
  }
  private var summaryMetrics: [(String, String)] {
    var values = [(kind == "pangolin" || kind == "resend" ? text("本页资源", "Resources on this page")
      : text("设备", "Devices"), rows.count.formatted())]
    let known = rows.compactMap { $0["online"] as? Bool }
    if !known.isEmpty {
      values.append((text("在线", "Online"), known.filter { $0 }.count.formatted()))
      values.append((text("离线", "Offline"), known.filter { !$0 }.count.formatted()))
    }
    return values
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if scopes.count > 1 {
        Picker(text("资源", "Resources"), selection: Binding(get: { active }, set: { section = $0 }))
        {
          ForEach(scopes, id: \.0) { Text($0.1).tag($0.0) }
        }
      }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(text("重试", "Retry")) { Task { await load() } }
        }
      }
      if loaded && active != "usage" && summaryMetrics.count > 1 {
        ListMetricStrip(metrics: summaryMetrics)
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        let identifier = rowID(row)
        VStack(alignment: .leading, spacing: 7) {
          Text(rowName(row)).font(.headline)
          if let online = row["online"] as? Bool {
            ListStatus(text: online ? text("在线", "Online") : text("离线", "Offline"),
              color: online ? .green : .secondary)
          }
          if let addresses = row["addresses"] as? [String] ?? row["ipAddresses"] as? [String] {
            ForEach(addresses, id: \.self) { address in
              HStack {
                Text(address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Button(text("复制 IP", "Copy IP"), systemImage: "doc.on.doc") {
                  UIPasteboard.general.string = address
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
              }
            }
          }
          Menu {
            Button(text("详情", "Details"), systemImage: "info.circle") {
              Task { await inspect(row) }
            }
            if kind == "tailscale" || kind == "headscale" {
              Button(text("路由", "Routes"), systemImage: "point.3.connected.trianglepath.dotted") {
                Task { await inspectRoutes(identifier) }
              }
            }
            if kind == "pangolin" && active == "public-resources" {
              Button(text("后端目标", "Backend targets")) {
                Task { await inspectPath("/public-resource/\(escaped(identifier))/targets") }
              }
            }
            ForEach(actions(row)) { action in
              Button(
                action.title, systemImage: action.method == "DELETE" ? "trash" : "pencil",
                role: action.method == "DELETE" ? .destructive : nil
              ) {
                var scoped = action
                scoped.selectedName = rowName(row) + " · " + identifier
                selected = scoped
              }.foregroundStyle(action.method == "DELETE" ? Color.red : Color.primary)
            }
          } label: {
            Label(text("操作", "Actions"), systemImage: "ellipsis.circle")
          }.disabled(busy)
        }.padding(.vertical, 4)
      }
      if loaded && !busy && rows.isEmpty && error == nil {
        EmptyResource(title: text("没有资源", "No resources"), systemImage: "tray") {
          if let create = createAction {
            WriteButton(api: api, title: create.title, resume: true) { selected = create }
          }
        }
      }
      if kind == "pangolin" || kind == "resend" {
        HStack {
          Button(text("上一页", "Previous")) {
            page -= 1
            if kind == "resend", !after.isEmpty { after.removeLast() }
            Task { await load() }
          }.disabled(page <= 1 || busy)
          Spacer()
          Text(String(page)).monospacedDigit()
          Spacer()
          Button(text("下一页", "Next")) {
            if kind == "resend", let id = rows.last?["id"] as? String { after.append(id) }
            page += 1
            Task { await load() }
          }.disabled(
            rows.isEmpty || busy || (kind == "resend" && !more)
              || (kind == "pangolin" && rows.count < 50))
        }.buttonStyle(.borderless)
      }
    }
    .navigationTitle(name)
    .navigationSubtitle(scopes.first { $0.0 == active }?.1 ?? "")
    .overlay { if busy { ProgressView() } }
    .refreshable { await load() }
    .onChange(of: active) { _, _ in
      page = 1
      after = []
      loaded = false
      rows = []
    }
    .task(id: active) { await load() }
    .toolbar {
      if let create = createAction {
        ToolbarItem(placement: .primaryAction) {
          WriteButton(api: api, title: create.title, resume: true) { selected = create }.disabled(
            busy)
        }
      }
    }
    .sheet(item: $selected) { action in
      IntegrationEdit(api: api, action: action, language: language) { await load() }
    }
    .sheet(isPresented: Binding(get: { inspecting != nil }, set: { if !$0 { inspecting = nil } })) {
      NavigationStack {
        ScrollView {
          Text(inspecting ?? "").font(.system(.caption, design: .monospaced)).textSelection(
            .enabled
          ).padding()
        }.navigationTitle(text("详情", "Details")).toolbar {
          Button(text("完成", "Done")) { inspecting = nil }
        }
      }
    }
  }
  private func safeDetails(_ value: Any) -> String {
    let forbidden = [
      "token", "secret", "password", "authorization", "body", "html", "text", "headers", "request",
      "response",
    ]
    func redact(_ value: Any) -> Any {
      if let object = value as? [String: Any] {
        return object.filter { pair in
          !forbidden.contains(where: { pair.key.lowercased().contains($0) })
        }.mapValues(redact)
      }
      if let array = value as? [Any] { return array.map(redact) }
      return value
    }
    guard
      let data = try? JSONSerialization.data(
        withJSONObject: redact(value), options: [.prettyPrinted, .sortedKeys])
    else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }
  private func escaped(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  }
  private func rowID(_ row: [String: Any]) -> String {
    if kind == "pangolin" {
      let specific = [
        "sites": "siteId", "private-resources": "siteResourceId",
        "public-resources": "resourceId", "domains": "domainId",
      ]
      if let key = specific[active], let value = row[key], !(value is NSNull) {
        return String(describing: value)
      }
    }
    for key in ["nodeId", "id", "resourceId", "siteResourceId", "siteId", "domainId"] {
      if let value = row[key] { return String(describing: value) }
    }
    return ""
  }
  private func rowName(_ row: [String: Any]) -> String {
    for key in ["givenName", "name", "hostname", "subject", "fullDomain", "baseDomain", "id"] {
      if let value = row[key], !String(describing: value).isEmpty {
        return String(describing: value)
      }
    }
    return name
  }
  @MainActor private func load() async {
    let id = UUID()
    let current = active
    requestID = id
    busy = true
    defer { if requestID == id { busy = false } }
    do {
      let data = try await api.request(
        "GET", endpoint,
        query: kind == "pangolin"
          ? ["page": String(page), "pageSize": "50"]
          : kind == "resend" && active != "usage"
            ? (after.last.map { ["limit": "50", "after": $0] } ?? ["limit": "50"]) : [:],
        purpose: kind == "resend" ? "observe" : "")
      let json = try JSONSerialization.jsonObject(with: data)
      guard requestID == id, current == active, !Task.isCancelled else { return }
      more = (json as? [String: Any])?["has_more"] as? Bool ?? false
      var value = json
      if let envelope = json as? [String: Any], let data = envelope["data"] { value = data }
      if let array = value as? [[String: Any]] {
        rows = array
      } else if let dictionary = value as? [String: Any] {
        let keys = [
          "devices", "nodes", "resources", "sites", "siteResources", "domains", "logs", "data",
        ]
        rows = keys.compactMap { dictionary[$0] as? [[String: Any]] }.first ?? [dictionary]
      } else {
        throw NSError(
          domain: "CFDeck", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: text(
              "无法读取服务返回的数据", "The service returned an unsupported response")
          ])
      }
      loaded = true
      error = nil
    } catch {
      guard requestID == id, current == active, !Task.isCancelled else { return }
      rows = []
      loaded = false
      self.error = error.localizedDescription
    }
  }
  @MainActor private func inspectPath(_ path: String) async {
    do {
      let data = try await api.request("GET", path, purpose: kind == "resend" ? "observe" : "")
      let json = try JSONSerialization.jsonObject(with: data)
      inspecting = safeDetails(json)
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func inspect(_ row: [String: Any]) async {
    let id = escaped(rowID(row))
    if kind == "tailscale" {
      await inspectPath("/device/" + id)
    } else if kind == "headscale" {
      await inspectPath("/node/" + id)
    } else if kind == "resend" && active == "emails" {
      await inspectPath("/emails/" + id)
    } else if kind == "pangolin"
      && ["public-resources", "private-resources", "sites"].contains(active)
    {
      let singular =
        active == "sites"
        ? "site" : active == "public-resources" ? "public-resource" : "private-resource"
      await inspectPath("/" + singular + "/" + id)
    } else {
      inspecting = safeDetails(row)
    }
  }
  @MainActor private func inspectRoutes(_ id: String) async {
    await inspectPath(
      kind == "tailscale" ? "/device/\(escaped(id))/routes" : "/node/\(escaped(id))")
  }
  private var createAction: IntegrationAction? {
    if kind == "resend" {
      return IntegrationAction(
        title: text("发送邮件…", "Send email…"), method: "POST", path: "/emails",
        fields: [
          ("from", text("发件人", "From")), ("to", text("收件人", "To")),
          ("subject", text("主题", "Subject")), ("text", text("正文", "Message")),
          ("scheduled_at", text("发送时间 ISO8601（选填）", "Schedule ISO8601 (optional)")),
        ], purpose: "send")
    }
    if kind == "pangolin" && active == "public-resources" {
      return IntegrationAction(
        title: text("添加公共资源…", "Add public resource…"), method: "PUT",
        path: "/org/\(escaped(resource))/public-resource",
        fields: [
          ("name", text("名称", "Name")), ("domainId", text("域名 ID", "Domain ID")),
          ("subdomain", text("子域名（留空使用根域名）", "Subdomain (empty for root domain)")),
        ])
    }
    return nil
  }
  private func actions(_ row: [String: Any]) -> [IntegrationAction] {
    let id = escaped(rowID(row))
    guard !id.isEmpty else { return [] }
    if kind == "tailscale" || kind == "headscale" {
      let path = kind == "tailscale" ? "/device/" + id : "/node/" + id
      var result = [
        IntegrationAction(
          title: text("重命名…", "Rename…"), method: "POST",
          path: path + (kind == "tailscale" ? "/name" : "/rename/{name}"),
          fields: [("name", text("新名称", "New name"))]),
        IntegrationAction(
          title: text("批准路由…", "Approve routes…"), method: "POST",
          path: path + (kind == "tailscale" ? "/routes" : "/approve_routes"),
          fields: [
            (
              "routes",
              text(
                "批准的 CIDR，每行一个（保留其他已批准路由）",
                "Approved CIDRs, one per line (include existing approvals)")
            )
          ]),
        IntegrationAction(
          title: text("移除设备…", "Remove device…"), method: "DELETE", path: path, fields: []),
      ]
      if kind == "tailscale" {
        result.insert(
          IntegrationAction(
            title: text("设备授权…", "Device authorization…"), method: "POST",
            path: path + "/authorized",
            fields: [("authorized", text("允许此设备接入", "Allow this device"))]), at: 1)
        result.insert(
          IntegrationAction(
            title: text("设备标签…", "Device tags…"), method: "POST", path: path + "/tags",
            fields: [("tags", text("标签（每行一个，留空清除）", "Tags (one per line, leave blank to clear)"))]),
          at: 2)
      }
      return result
    }
    if kind == "resend" && active == "emails" {
      guard row["last_event"] as? String == "scheduled" || row["status"] as? String == "scheduled"
      else { return [] }
      return [
        IntegrationAction(
          title: text("修改发送时间…", "Reschedule…"), method: "PATCH", path: "/emails/" + id,
          fields: [("scheduled_at", text("发送时间 ISO8601", "Schedule ISO8601"))], purpose: "schedule"),
        IntegrationAction(
          title: text("取消发送…", "Cancel send…"), method: "POST", path: "/emails/" + id + "/cancel",
          fields: [], purpose: "schedule"),
      ]
    }
    if kind == "pangolin" && ["private-resources", "sites"].contains(active) {
      let path = (active == "sites" ? "/site/" : "/private-resource/") + id
      var result = [
        IntegrationAction(
          title: text("重命名…", "Rename…"), method: "POST", path: path,
          fields: [
            (
              "name",
              text(
                active == "sites" ? "站点名称" : "资源名称",
                active == "sites" ? "Site name" : "Resource name")
            )
          ]),
        IntegrationAction(title: text("删除…", "Delete…"), method: "DELETE", path: path, fields: []),
      ]
      if active == "private-resources" {
        result.insert(
          IntegrationAction(
            title: text("启用状态…", "Enabled status…"), method: "POST", path: path,
            fields: [("enabled", text("启用", "Enabled"))]), at: 1)
      }
      return result
    }
    if kind == "pangolin" && active == "public-resources" {
      let path = "/public-resource/" + id
      return [
        IntegrationAction(
          title: text("重命名…", "Rename…"), method: "POST", path: path,
          fields: [("name", text("新名称", "New name"))]),
        IntegrationAction(
          title: text("添加后端目标…", "Add backend target…"), method: "PUT", path: path + "/target",
          fields: [
            ("siteId", text("站点 ID", "Site ID")), ("ip", text("IP 或主机名", "IP or hostname")),
            ("port", text("端口", "Port")), ("method", text("协议 http/https", "Protocol http/https")),
          ]),
        IntegrationAction(
          title: text("修改后端目标…", "Edit backend target…"), method: "POST",
          path: "/target/{targetId}",
          fields: [
            ("targetId", text("目标 ID", "Target ID")), ("siteId", text("站点 ID", "Site ID")),
            ("ip", text("IP 或主机名", "IP or hostname")), ("port", text("端口", "Port")),
            ("method", text("协议 http/https", "Protocol http/https")),
          ], owningResource: id),
        IntegrationAction(
          title: text("删除后端目标…", "Delete backend target…"), method: "DELETE",
          path: "/target/{targetId}", fields: [("targetId", text("目标 ID", "Target ID"))],
          owningResource: id),
        IntegrationAction(
          title: text("启用状态…", "Enabled status…"), method: "POST", path: path,
          fields: [("enabled", text("启用", "Enabled"))]),
        IntegrationAction(
          title: text("删除资源…", "Delete resource…"), method: "DELETE", path: path, fields: []),
      ]
    }
    return []
  }
}
private struct IntegrationEdit: View {
  let api: API
  let action: IntegrationAction
  let language: String
  let refresh: () async -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var values: [String: String] = [:]
  @State private var reviewing = false
  @State private var busy = false
  @State private var error: String?
  @State private var snapshot: [String: Any]?
  @State private var routeSnapshot: [String: Any]?
  @State private var loading = false
  @State private var submitted = false
  @State private var receiptPath: String?
  @State private var receiptExpected: [String: Any] = [:]
  @State private var receiptDelete = false
  private var isTarget: Bool { action.path.hasPrefix("/target/") }
  private var targetPath: String? {
    guard let number = Int(values["targetId"] ?? ""), number > 0 else { return nil }
    return "/target/" + String(number)
  }
  private var identityPath: String? {
    if isTarget { return targetPath }
    if action.method == "PUT"
      || (action.path == "/emails" && action.method == "POST")
    {
      return nil
    }
    var parts = action.path.split(separator: "/").map(String.init)
    guard parts.count >= 2 else { return nil }
    parts = Array(parts.prefix(2))
    return "/" + parts.joined(separator: "/")
  }
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: api)
        if !action.selectedName.isEmpty { Text(action.selectedName).font(.callout) }
        Section {
          ForEach(action.fields, id: \.0) { key, title in
            if ["enabled", "authorized"].contains(key) {
              Toggle(
                title,
                isOn: Binding(
                  get: { values[key] == "true" }, set: { values[key] = $0 ? "true" : "false" }))
            } else {
              LabeledContent(title) {
                TextField(
                  title, text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 }),
                  axis: ["text", "routes", "tags"].contains(key) ? .vertical : .horizontal
                ).multilineTextAlignment(.trailing).textInputAutocapitalization(.never)
                  .autocorrectionDisabled()
              }
            }
          }
        }.disabled(submitted || busy || loading)
        if isTarget && !submitted {
          Button(language.hasPrefix("en") ? "Load target" : "读取目标") { Task { await prepare() } }
            .disabled(loading || busy || targetPath == nil)
        }
        if let error {
          Text(error).foregroundStyle(.red)
          if !submitted && !isTarget && identityPath != nil && snapshot == nil {
            Button(language.hasPrefix("en") ? "Retry loading" : "重新读取") { Task { await prepare() } }
              .disabled(loading || busy)
          }
        }
        if submitted && receiptPath != nil {
          Button(language.hasPrefix("en") ? "Check result" : "核对结果") {
            Task { await verifyResult() }
          }
          .disabled(busy || receiptPath == nil)
        }
      }.navigationTitle(action.title.replacingOccurrences(of: "…", with: ""))
        .onChange(of: values["targetId"]) { _, _ in
          if !submitted {
            snapshot = nil
            error = nil
          }
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(
              submitted
                ? (language.hasPrefix("en") ? "Done" : "完成")
                : (language.hasPrefix("en") ? "Cancel" : "取消")
            ) { dismiss() }.disabled(busy)
          }
          ToolbarItem(placement: .confirmationAction) {
            WriteButton(
              api: api, title: commitTitle, icon: action.method == "DELETE" ? "trash" : "checkmark"
            ) {
              do {
                _ = try IntegrationPayload.prepare(
                  fields: action.fields.map(\.0), values: values, path: action.path,
                  method: action.method)
                reviewing = true
              } catch { self.error = error.localizedDescription }
            }.disabled(busy || loading || submitted)
          }
        }
    }
    .interactiveDismissDisabled(busy)
    .task { await prepare() }
    .alert(language.hasPrefix("en") ? "Confirm changes" : "确认修改", isPresented: $reviewing) {
      Button(language.hasPrefix("en") ? "Cancel" : "取消", role: .cancel) {}
      Button(
        commitTitle,
        role: action.method == "DELETE" ? .destructive : nil
      ) {
        Task { await save() }
      }
    } message: {
      Text(reviewSummary)
    }
  }
  private var commitTitle: String {
    let en = language.hasPrefix("en")
    if action.method == "DELETE" { return en ? "Delete" : "删除" }
    if action.path == "/emails" { return en ? "Send" : "发送" }
    if action.path.hasSuffix("/cancel") { return en ? "Cancel send" : "取消发送" }
    return en ? "Save" : "保存"
  }
  private var reviewSummary: String {
    let en = language.hasPrefix("en")
    var lines = [action.title.replacingOccurrences(of: "…", with: ""), action.selectedName]
    for (key, label) in action.fields where key != "text" {
      let value = values[key] ?? ""
      let detail: String
      if ["authorized", "enabled"].contains(key) {
        detail = value == "true" ? (en ? "On" : "开启") : (en ? "Off" : "关闭")
      } else if ["tags", "routes"].contains(key) && value.trimmed.isEmpty {
        detail = en ? "Clear all" : "全部清除"
      } else {
        detail = String(value.prefix(160))
      }
      if !detail.isEmpty { lines.append(label + " · " + detail) }
    }
    return lines.filter { !$0.isEmpty }.joined(separator: "\n")
  }
  private func unwrap(_ data: Data) throws -> [String: Any] {
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw DeckError.unexpected
    }
    let body = json["data"] as? [String: Any] ?? json
    return body["node"] as? [String: Any] ?? body["device"] as? [String: Any]
      ?? body["target"] as? [String: Any] ?? body["resource"] as? [String: Any] ?? body
  }
  private func stable(_ value: [String: Any]) -> [String: Any] {
    let keys: Set<String> = [
      "id", "nodeId", "resourceId", "name", "givenName", "hostname", "expiry", "approvedRoutes",
      "approved_routes", "enabled", "domainId", "ip", "port", "siteId", "method", "scheduled_at",
      "last_event", "authorized", "tags", "subdomain", "mode", "destination", "destinationPort",
      "siteResourceId",
    ]
    return value.filter {
      keys.contains($0.key) || (isTarget && IntegrationPayload.targetKeys.contains($0.key))
    }
  }
  @MainActor private func prepare() async {
    guard !submitted, !loading, !busy else { return }
    loading = true
    snapshot = nil
    error = nil
    defer { loading = false }
    do {
      guard let target = identityPath else { return }
      let current = try unwrap(await api.request("GET", target, purpose: action.purpose))
      if isTarget {
        guard let id = targetPath?.split(separator: "/").last.map(String.init),
          String(describing: current["targetId"] ?? current["id"] ?? "") == id,
          action.owningResource.map({ String(describing: current["resourceId"] ?? "") == $0 })
            ?? true
        else { throw DeckError.conflict }
      }
      if action.path.hasSuffix("/routes") && action.path.hasPrefix("/device/") {
        let raw = try unwrap(await api.request("GET", target + "/routes"))
        routeSnapshot = raw
        values["routes"] = (raw["enabledRoutes"] as? [String] ?? []).joined(separator: "\n")
      } else if action.path.hasSuffix("/approve_routes") {
        values["routes"] =
          (current["approvedRoutes"] as? [String] ?? current["approved_routes"] as? [String] ?? [])
          .joined(separator: "\n")
      }
      if action.fields.contains(where: { $0.0 == "name" }) {
        values["name"] = current["givenName"] as? String ?? current["name"] as? String ?? ""
      }
      for (key, _) in action.fields where key != "routes" && key != "name" && key != "targetId" {
        if ["enabled", "authorized"].contains(key), let value = current[key] as? Bool {
          values[key] = value ? "true" : "false"
        } else if let value = current[key] as? [String] {
          values[key] = value.joined(separator: "\n")
        } else if let value = current[key] {
          values[key] = String(describing: value)
        }
      }
      snapshot = current
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func save() async {
    guard !busy, !submitted else { return }
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites else { throw DeckError.denied }
      var checkedResource: [String: Any]?
      if let target = identityPath {
        guard let snapshot else {
          throw DeckError(
            "无法核对原设置，请重新读取后保存", "Unable to verify the original settings. Reload and save again.")
        }
        let latest = try unwrap(await api.request("GET", target, purpose: action.purpose))
        checkedResource = latest
        guard NSDictionary(dictionary: stable(latest)).isEqual(to: stable(snapshot)) else {
          throw DeckError.conflict
        }
        if let routeSnapshot {
          let current = try unwrap(await api.request("GET", target + "/routes"))
          guard NSDictionary(dictionary: current).isEqual(to: routeSnapshot) else {
            throw DeckError.conflict
          }
        }
      }
      let prepared = try IntegrationPayload.prepare(
        fields: action.fields.map(\.0), values: values, path: action.path, method: action.method)
      var payload = prepared.body
      let path = prepared.path
      if let routes = payload["routes"] as? [String] {
        let advertised =
          routeSnapshot?["advertisedRoutes"] as? [String] ?? snapshot?["availableRoutes"]
          as? [String] ?? snapshot?["available_routes"] as? [String]
        if let advertised {
          guard Set(routes).isSubset(of: Set(advertised)) else {
            throw DeckError("只能批准此设备已广播的路由", "Only advertised routes can be approved")
          }
        }
      }
      if action.path.hasSuffix("/target") { payload["enabled"] = true }
      if isTarget {
        guard let snapshot, let id = targetPath?.split(separator: "/").last.map(String.init) else {
          throw DeckError("请先读取目标后再保存", "Load the target before saving.")
        }
        guard let current = checkedResource else { throw DeckError.conflict }
        if action.method == "POST" {
          payload = try IntegrationPayload.targetUpdate(
            payload, expected: snapshot, current: current,
            id: id, resource: action.owningResource)
        } else {
          guard String(describing: current["targetId"] ?? current["id"] ?? "") == id,
            NSDictionary(dictionary: stable(current)).isEqual(to: stable(snapshot))
          else { throw DeckError.conflict }
        }
      }
      let body = payload.isEmpty ? nil : try JSONSerialization.data(withJSONObject: payload)
      receiptPath = identityPath
      receiptExpected = payload
      receiptDelete = action.method == "DELETE"
      if let name = values["name"], !name.isEmpty { receiptExpected["name"] = name }
      if action.path.hasSuffix("/cancel") { receiptExpected = ["last_event": "canceled"] }
      if action.path.hasSuffix("/routes") { receiptPath = (identityPath ?? "") + "/routes" }
      submitted = true
      do {
        let response = try await api.request(
          action.method, path, body: body, purpose: action.purpose)
        if action.method == "PUT" || action.path == "/emails" {
          let result = try unwrap(response)
          if path == "/emails", let id = result["id"] as? String, !id.isEmpty {
            receiptPath = "/emails/" + id.segment
          } else if path.hasSuffix("/target"), let id = result["targetId"] ?? result["id"] {
            receiptPath = "/target/" + String(describing: id).segment
          } else if path.hasSuffix("/public-resource"),
            let id = result["resourceId"] ?? result["id"]
          {
            receiptPath = "/public-resource/" + String(describing: id).segment
          }
        }
      } catch let failure as DeckError {
        if let status = failure.status, (400..<500).contains(status), status != 408 {
          submitted = false
        }
        throw failure
      }
      busy = false
      await verifyResult()
    } catch {
      self.error =
        submitted
        ? (language.hasPrefix("en")
          ? "Request sent. The result is unconfirmed. Check the result or refresh the list before trying again."
          : "请求已发送，结果尚未确认。请核对结果或刷新列表后再操作。")
        : error.localizedDescription
    }
  }

  @MainActor private func verifyResult() async {
    guard submitted, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      guard let path = receiptPath else { throw DeckError.unexpected }
      if receiptDelete {
        do {
          _ = try await api.request("GET", path, purpose: action.purpose)
          throw DeckError.unexpected
        } catch let failure as DeckError where failure.status == 404 {}
      } else {
        let purpose = action.path == "/emails" ? "observe" : action.purpose
        let actual = try unwrap(await api.request("GET", path, purpose: purpose))
        guard
          IntegrationPayload.observed(
            actual, matches: receiptExpected,
            deviceName: action.path.hasPrefix("/device/") && action.path.hasSuffix("/name"))
        else { throw DeckError.unexpected }
      }
      await refresh()
      dismiss()
    } catch {
      self.error =
        language.hasPrefix("en")
        ? "Request sent. The result is unconfirmed. Check the result or refresh the list before trying again."
        : "请求已发送，结果尚未确认。请核对结果或刷新列表后再操作。"
    }
  }
}
