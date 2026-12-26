import SwiftUI

struct SSLSettings: View {
  let api: API
  let zone: Zone
  @Environment(\.locale) private var locale
  @State private var mode: [String: Any]?
  @State private var automatic: [String: Any]?
  @State private var universal: [String: Any]?
  @State private var edge: [[String: Any]] = []
  @State private var origin: [[String: Any]] = []
  @State private var edgeLoaded = false
  @State private var originLoaded = false
  @State private var errors: [String] = []
  @State private var page = 1
  @State private var busy = false
  @State private var proposal: SSLProposal?
  @State private var detail: String?
  @State private var creatingOrigin = false
  @State private var revocation: JSON?
  @State private var confirmation = ""
  private var root: String { "/zones/\(zone.id)" }
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if edgeLoaded || originLoaded {
        ListMetricStrip(metrics: [
          (text("本页边缘证书组", "Edge packs on this page"), edgeLoaded ? edge.count.formatted() : "—"),
          (
            text("本页源站证书", "Origin certificates on this page"),
            originLoaded ? origin.count.formatted() : "—"
          ),
        ])
      }
      ForEach(Array(errors.enumerated()), id: \.offset) { _, issue in
        Text(issue).foregroundStyle(.red).font(.caption)
      }
      Section(text("加密设置", "Encryption")) {
        if let automatic, let value = automatic["value"] as? String {
          LabeledContent(
            text("模式", "Mode"),
            value: value == "auto" ? text("自动", "Automatic") : text("自定义", "Custom"))
          if automatic["editable"] as? Bool != false {
            WriteButton(
              api: api, title: text("切换模式…", "Change mode…"), icon: "slider.horizontal.3",
              resume: true
            ) {
              proposal = SSLProposal(
                title: text("切换加密模式", "Change encryption mode"),
                path: root + "/settings/ssl_automatic_mode", before: automatic,
                body: ["value": value == "auto" ? "custom" : "auto"], universal: false)
            }
          }
        } else {
          Text(text("自动模式不可用", "Automatic mode unavailable")).foregroundStyle(.secondary)
        }
        if let mode, let value = mode["value"] as? String {
          LabeledContent("SSL/TLS", value: modeName(value))
          if mode["editable"] as? Bool != false
            && automatic?["value"] as? String == "custom"
          {
            Menu(text("更改加密级别…", "Change encryption level…")) {
              ForEach(["off", "flexible", "full", "strict"], id: \.self) { next in
                Button(modeName(next), systemImage: "lock.shield") {
                  proposal = SSLProposal(
                    title: modeName(next), path: root + "/settings/ssl", before: mode,
                    body: ["value": next], universal: false)
                }.disabled(next == value)
              }
            }
          }
        } else {
          Text(text("加密级别不可用", "Encryption level unavailable")).foregroundStyle(.secondary)
        }
        Text(
          text(
            "Full (strict) 要求源站证书有效，Flexible 与 Off 会降低传输保护",
            "Full (strict) requires a valid origin certificate. Flexible and Off reduce transport protection"
          )
        ).font(.caption).foregroundStyle(.secondary)
      }
      Section("Universal SSL") {
        if let universal, let enabled = universal["enabled"] as? Bool {
          LabeledContent(
            text("状态", "Status"), value: enabled ? text("已启用", "Enabled") : text("已停用", "Disabled"))
          if universal["editable"] as? Bool != false {
            WriteButton(
              api: api, title: enabled ? text("停用…", "Disable…") : text("启用…", "Enable…"),
              icon: "lock.shield", resume: true
            ) {
              proposal = SSLProposal(
                title: "Universal SSL", path: root + "/ssl/universal/settings", before: universal,
                body: ["enabled": !enabled], universal: true)
            }
          }
        } else {
          Text(text("无权读取或暂不可用", "Permission missing or temporarily unavailable")).foregroundStyle(
            .secondary)
        }
      }
      Section(text("边缘证书组", "Edge certificate packs")) {
        ForEach(Array(edge.enumerated()), id: \.offset) { _, item in
          certificate(item, origin: false)
        }
        if edge.isEmpty {
          Text(text("当前页没有可用证书", "No certificates available on this page")).foregroundStyle(
            .secondary)
        }
      }
      Section(text("源站证书", "Origin certificates")) {
        WriteButton(
          api: api, title: text("申请源站证书…", "Create origin certificate…"), icon: "plus", resume: true
        ) {
          creatingOrigin = true
        }.disabled(busy)
        ForEach(Array(origin.enumerated()), id: \.offset) { _, item in
          certificate(item, origin: true)
            .swipeActions { revokeButton(item) }
            .contextMenu { revokeButton(item) }
        }
        if origin.isEmpty {
          Text(text("当前页没有可用证书", "No certificates available on this page")).foregroundStyle(
            .secondary)
        }
      }
      HStack {
        Button(text("上一页", "Previous")) {
          page -= 1
          Task { await load() }
        }.disabled(page <= 1 || busy)
        Spacer()
        Text(String(page))
        Spacer()
        Button(text("下一页", "Next")) {
          page += 1
          Task { await load() }
        }.disabled((edge.count < 50 && origin.count < 50) || busy)
      }
    }.navigationTitle("SSL/TLS")
      .navigationSubtitle(text("加密级别与边缘、源站证书", "Encryption and edge / origin certificates"))
      .toolbar {
        WriteButton(api: api, title: text("申请源站证书…", "Create origin certificate…"), resume: true) {
          creatingOrigin = true
        }.disabled(busy)
      }
      .task { await load() }.refreshable { await load() }
      .overlay { if busy { ProgressView() } }
      .alert(
        text("吊销源站证书？", "Revoke origin certificate?"),
        isPresented: Binding(
          get: { revocation != nil }, set: { if !$0 { revocation = nil } }
        )
      ) {
        TextField(zone.name, text: $confirmation).autocorrectionDisabled()
          .textInputAutocapitalization(.never)
        Button(text("取消", "Cancel"), role: .cancel) { revocation = nil }
        Button(text("吊销", "Revoke"), role: .destructive) {
          if let certificate = revocation { Task { await revoke(certificate) } }
        }.disabled(confirmation.trimmed.lowercased() != zone.name.lowercased())
      } message: {
        Text(
          text(
            "吊销无法撤回，使用此证书的源站可能中断 HTTPS。输入当前域名以确认\n",
            "Revocation cannot be undone and may interrupt HTTPS at origins using this certificate. Type the domain to confirm\n"
          ) + zone.name)
      }
      .sheet(isPresented: $creatingOrigin) {
        OriginCertificateView(api: api, zone: zone) { await load() }
      }
      .sheet(item: $proposal) { item in
        SSLConfirm(api: api, proposal: item, english: locale.identifier.hasPrefix("en")) {
          await load()
        }
      }
      .sheet(isPresented: Binding(get: { detail != nil }, set: { if !$0 { detail = nil } })) {
        NavigationStack {
          ScrollView {
            Text(detail ?? "").font(.caption.monospaced()).textSelection(.enabled).padding()
          }.navigationTitle(text("证书详情", "Certificate details")).toolbar {
            Button(text("完成", "Done")) { detail = nil }
          }
        }
      }
  }
  @ViewBuilder private func revokeButton(_ item: [String: Any]) -> some View {
    if item["revoked_at"] == nil || item["revoked_at"] is NSNull {
      Button(text("吊销证书…", "Revoke certificate…"), systemImage: "xmark.seal", role: .destructive) {
        do {
          revocation = try JSON(data: JSONSerialization.data(withJSONObject: item))
          confirmation = ""
        } catch { errors.append(error.localizedDescription) }
      }.disabled(busy || !api.allowWrites)
    }
  }
  @MainActor private func revoke(_ certificate: JSON) async {
    guard !busy else { return }
    busy = true
    do {
      try await OriginRevocation(original: certificate, zone: zone).revoke(
        api: api, confirmation: confirmation)
      revocation = nil
      busy = false
      await load()
    } catch {
      revocation = nil
      busy = false
      errors.append(error.localizedDescription)
    }
  }
  private func modeName(_ value: String) -> String {
    switch value {
    case "off": return text("关闭", "Off")
    case "flexible": return "Flexible"
    case "full": return "Full"
    case "strict": return "Full (strict)"
    default: return value
    }
  }
  private func certificate(_ item: [String: Any], origin: Bool) -> some View {
    Button {
      let allowed = item.filter {
        [
          "id", "type", "status", "hosts", "hostnames", "certificate_authority", "certificates",
          "expires_on", "request_type", "certificate", "revoked_at",
        ].contains($0.key)
      }
      detail =
        (try? String(
          data: JSONSerialization.data(
            withJSONObject: allowed, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8))
        ?? ""
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        Text((item[origin ? "hostnames" : "hosts"] as? [String] ?? []).joined(separator: ", "))
          .foregroundStyle(.primary)
        let state = item["revoked_at"] is String ? "revoked" : item["status"] as? String ?? ""
        if !state.isEmpty {
          ListStatus(
            text: certificateStatus(state),
            color: state == "active"
              ? .green : state == "revoked" || state == "expired" ? .red : .orange)
        } else if let type = item["request_type"] as? String {
          Text(type).font(.caption).foregroundStyle(.secondary)
        }
        if let date = item["expires_on"] as? String, !date.isEmpty {
          Text(text("到期 · ", "Expires · ") + listDate(date, locale: locale))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
      }
    }
  }
  private func certificateStatus(_ state: String) -> String {
    switch state {
    case "active": return text("已生效", "Active")
    case "revoked": return text("已吊销", "Revoked")
    case "expired": return text("已过期", "Expired")
    case "pending_validation": return text("等待验证", "Pending validation")
    case "pending_issuance": return text("等待签发", "Pending issuance")
    case "pending_deployment": return text("等待部署", "Pending deployment")
    case "initializing": return text("初始化中", "Initializing")
    default: return state
    }
  }
  @MainActor private func load() async {
    busy = true
    defer { busy = false }
    errors = []
    edgeLoaded = false
    originLoaded = false
    do { mode = try await sslResult(api, "GET", root + "/settings/ssl") as? [String: Any] } catch {
      mode = nil
      errors.append(error.localizedDescription)
    }
    do {
      automatic =
        try await sslResult(api, "GET", root + "/settings/ssl_automatic_mode") as? [String: Any]
    } catch {
      automatic = nil
      errors.append(error.localizedDescription)
    }
    do {
      universal =
        try await sslResult(api, "GET", root + "/ssl/universal/settings") as? [String: Any]
    } catch {
      universal = nil
      errors.append(error.localizedDescription)
    }
    do {
      edge =
        try await sslResult(
          api, "GET", root + "/ssl/certificate_packs",
          query: ["page": String(page), "per_page": "50"]) as? [[String: Any]] ?? []
      edgeLoaded = true
    } catch {
      edge = []
      errors.append(error.localizedDescription)
    }
    do {
      origin =
        try await sslResult(
          api, "GET", "/certificates",
          query: ["zone_id": zone.id, "page": String(page), "per_page": "50"]) as? [[String: Any]]
        ?? []
      originLoaded = true
    } catch {
      origin = []
      errors.append(error.localizedDescription)
    }
  }
}
private struct SSLProposal: Identifiable {
  let id = UUID()
  let title: String
  let path: String
  let before: [String: Any]
  let body: [String: Any]
  let universal: Bool
}
private func sslResult(
  _ api: API, _ method: String, _ path: String, query: [String: String] = [:],
  body: [String: Any]? = nil
) async throws -> Any {
  let data = try await api.request(
    method, path, query: query,
    body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
  let json = try JSONSerialization.jsonObject(with: data)
  return (json as? [String: Any])?["result"] ?? json
}
private struct SSLConfirm: View {
  let api: API
  let proposal: SSLProposal
  let english: Bool
  let refresh: () async -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var accepted = false
  @State private var busy = false
  @State private var error: String?
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: api)
        Text(proposal.title)
        if proposal.universal && proposal.body["enabled"] as? Bool == false {
          Text(
            english
              ? "Disabling Universal SSL can interrupt HTTPS. Verify another active edge certificate covers every public hostname."
              : "停用 Universal SSL 可能中断 HTTPS。请确认其他有效边缘证书已覆盖全部公网域名"
          ).foregroundStyle(.orange)
        }
        Toggle(english ? "I reviewed this change" : "已核对修改影响", isOn: $accepted)
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle(english ? "Confirm change" : "确认修改").toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(english ? "Cancel" : "取消") { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(english ? "Apply" : "应用") { Task { await apply() } }.disabled(
            !accepted || busy || !api.allowWrites)
        }
      }
    }
  }
  @MainActor private func apply() async {
    busy = true
    defer { busy = false }
    do {
      let current = try await sslResult(api, "GET", proposal.path) as? [String: Any] ?? [:]
      let keys = proposal.universal ? ["enabled"] : ["value", "modified_on"]
      guard
        keys.allSatisfy({
          String(describing: current[$0] ?? "") == String(describing: proposal.before[$0] ?? "")
        })
      else {
        throw NSError(
          domain: "CFDeck", code: 409,
          userInfo: [
            NSLocalizedDescriptionKey: english
              ? "Setting changed. Refresh and review again." : "设置已变化，请刷新后重新核对"
          ])
      }
      if proposal.path.hasSuffix("/ssl"), !proposal.universal {
        let base = String(proposal.path.dropLast(3))
        let automation =
          try await sslResult(api, "GET", base + "ssl_automatic_mode") as? [String: Any]
        guard automation?["value"] as? String == "custom" else {
          throw NSError(
            domain: "CFDeck", code: 409,
            userInfo: [
              NSLocalizedDescriptionKey: english
                ? "Switch to Custom mode before changing the encryption level." : "请先切换到自定义模式"
            ])
        }
      }
      _ = try await sslResult(api, "PATCH", proposal.path, body: proposal.body)
      let after = try await sslResult(api, "GET", proposal.path) as? [String: Any] ?? [:]
      guard
        proposal.body.allSatisfy({
          String(describing: after[$0.key] ?? "") == String(describing: $0.value)
        })
      else {
        throw NSError(
          domain: "CFDeck", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: english
              ? "Change not confirmed. Refresh before retrying." : "尚未确认修改成功，请刷新后再决定是否重试"
          ])
      }
      await refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
