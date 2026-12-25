import SwiftUI

private struct IntegrationAction: Identifiable {
  let id = UUID()
  let title: String
  let method: String
  let path: String
  let fields: [(String, String)]
  var purpose = ""
  var owningResource: String? = nil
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
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      Section {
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
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        let identifier = rowID(row)
        VStack(alignment: .leading, spacing: 7) {
          Text(rowName(row)).font(.headline)
          if let online = row["online"] as? Bool {
            Label(
              online ? text("在线", "Online") : text("离线", "Offline"),
              systemImage: online ? "circle.fill" : "circle"
            ).font(.caption).foregroundStyle(online ? .green : .secondary)
          }
          if let addresses = row["addresses"] as? [String] ?? row["ipAddresses"] as? [String] {
            ForEach(addresses, id: \.self) { address in
              Text(address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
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
                selected = action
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
          }.disabled(rows.isEmpty || busy || (kind == "resend" && !more))
        }
      }
    }
    .navigationTitle(name)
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
    for key in ["nodeId", "id", "resourceId", "siteId", "domainId"] {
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
          ("subdomain", text("子域名", "Subdomain")),
        ])
    }
    return nil
  }
  private func actions(_ row: [String: Any]) -> [IntegrationAction] {
    let id = escaped(rowID(row))
    guard !id.isEmpty else { return [] }
    if kind == "tailscale" || kind == "headscale" {
      let path = kind == "tailscale" ? "/device/" + id : "/node/" + id
      return [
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
    }
    if kind == "resend" && active == "emails" {
      return [
        IntegrationAction(
          title: text("修改发送时间…", "Reschedule…"), method: "PATCH", path: "/emails/" + id,
          fields: [("scheduled_at", text("发送时间 ISO8601", "Schedule ISO8601"))], purpose: "schedule"),
        IntegrationAction(
          title: text("取消发送…", "Cancel send…"), method: "POST", path: "/emails/" + id + "/cancel",
          fields: [], purpose: "schedule"),
      ]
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
          title: text("暂停资源…", "Pause resource…"), method: "POST", path: path,
          fields: [("enabled", text("启用状态 true/false", "Enabled true/false"))]),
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
  @State private var confirmation = false
  @State private var busy = false
  @State private var error: String?
  @State private var snapshot: [String: Any]?
  @State private var routeSnapshot: [String: Any]?
  @State private var loading = false
  private var identityPath: String? {
    if action.path.hasPrefix("/target/") || action.method == "PUT"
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
        Section {
          ForEach(action.fields, id: \.0) { key, title in
            TextField(
              title, text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 }),
              axis: key == "text" || key == "routes" ? .vertical : .horizontal
            ).textInputAutocapitalization(.never).autocorrectionDisabled()
          }
        }
        Section {
          Text(action.path).font(.caption.monospaced()).textSelection(.enabled)
          Toggle(language.hasPrefix("en") ? "Confirm this change" : "确认执行此修改", isOn: $confirmation)
        }
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle(action.title.replacingOccurrences(of: "…", with: ""))
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(language.hasPrefix("en") ? "Cancel" : "取消") { dismiss() }.disabled(busy)
          }
          ToolbarItem(placement: .confirmationAction) {
            WriteButton(
              api: api, title: language.hasPrefix("en") ? "Save" : "保存", icon: "checkmark"
            ) { Task { await save() } }.disabled(
              busy || loading || !confirmation
                || (identityPath != nil && snapshot == nil))
          }
        }
    }.task { await prepare() }
  }
  private func unwrap(_ data: Data) throws -> [String: Any] {
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw DeckError.unexpected
    }
    let body = json["data"] as? [String: Any] ?? json
    return body["node"] as? [String: Any] ?? body["device"] as? [String: Any] ?? body["resource"]
      as? [String: Any] ?? body
  }
  private func stable(_ value: [String: Any]) -> [String: Any] {
    let keys: Set<String> = [
      "id", "nodeId", "resourceId", "name", "givenName", "hostname", "expiry", "approvedRoutes",
      "approved_routes", "enabled", "domainId", "ip", "port", "siteId", "method", "scheduled_at",
      "last_event",
    ]
    return value.filter { keys.contains($0.key) }
  }
  @MainActor private func prepare() async {
    loading = true
    defer { loading = false }
    do {
      guard let target = identityPath else { return }
      let current = try unwrap(await api.request("GET", target, purpose: action.purpose))
      snapshot = current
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
      if action.fields.contains(where: { $0.0 == "enabled" }) {
        values["enabled"] = (current["enabled"] as? Bool ?? false) ? "true" : "false"
      }
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func save() async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites else { throw DeckError.denied }
      if let target = identityPath {
        guard let snapshot else { throw DeckError.unexpected }
        let latest = try unwrap(await api.request("GET", target, purpose: action.purpose))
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
      var payload: [String: Any] = [:]
      var path = action.path
      for (key, _) in action.fields {
        let value = (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if key == "scheduled_at" && value.isEmpty { continue }
        guard !value.isEmpty || key == "routes" else {
          throw NSError(
            domain: "CFDeck", code: 1,
            userInfo: [
              NSLocalizedDescriptionKey: language.hasPrefix("en")
                ? "Complete all fields" : "请填写完整字段"
            ])
        }
        if path.contains("{\(key)}") {
          path = path.replacingOccurrences(
            of: "{\(key)}",
            with: value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
          continue
        }
        if ["port", "siteId", "domainId"].contains(key) {
          guard let number = Int(value), number > 0 else {
            throw NSError(
              domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(key) 需要正整数"])
          }
          payload[key] = number
        } else if key == "to" || key == "routes" {
          payload[key] = value.components(separatedBy: .newlines).filter { !$0.isEmpty }
        } else if key == "enabled" {
          guard value == "true" || value == "false" else {
            throw NSError(
              domain: "CFDeck", code: 1,
              userInfo: [NSLocalizedDescriptionKey: "enabled 需要 true 或 false"])
          }
          payload[key] = value == "true"
        } else {
          payload[key] = value
        }
      }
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
      if action.path.contains("public-resource") && action.method == "PUT" {
        payload["mode"] = "http"
      }
      if action.path.hasSuffix("/target") { payload["enabled"] = true }
      if action.path.hasPrefix("/target/") {
        let currentData = try await api.request("GET", path)
        let json = try JSONSerialization.jsonObject(with: currentData) as? [String: Any]
        let data = json?["data"] as? [String: Any]
        let current = data?["target"] as? [String: Any] ?? data ?? json ?? [:]
        guard current["targetId"] != nil || current["id"] != nil else {
          throw NSError(
            domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法验证目标身份"])
        }
        if let expected = action.owningResource,
          String(describing: current["resourceId"] ?? "") != expected
        {
          throw NSError(
            domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "目标不属于所选公共资源"])
        }
        if action.method == "POST" {
          var merged = current
          for (key, value) in payload { merged[key] = value }
          for key in ["targetId", "id", "resourceId", "createdAt", "updatedAt"] {
            merged.removeValue(forKey: key)
          }
          payload = merged
        }
      }
      let body = payload.isEmpty ? nil : try JSONSerialization.data(withJSONObject: payload)
      _ = try await api.request(action.method, path, body: body, purpose: action.purpose)
      await refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
