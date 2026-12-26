import SwiftUI

struct AccessServiceTokens: View {
  let api: API
  @Environment(\.locale) private var l
  @State private var rows: [JSON] = []
  @State private var editor: AccessTokenEditorItem?
  @State private var pending: AccessTokenAction?
  @State private var issued: AccessTokenSecretItem?
  @State private var busy = false
  @State private var error = ""
  @State private var loaded = false
  private var service: AccessServiceTokenService { AccessServiceTokenService(api: api) }
  private var summaryMetrics: [(String, String)] {
    var values = [(l.t("服务令牌", "Service tokens"), rows.count.formatted())]
    if !rows.isEmpty && rows.allSatisfy({ $0["enabled"] == .bool(true) || $0["enabled"] == .bool(false) }) {
      values.append((l.t("已启用", "Enabled"), rows.filter { $0["enabled"] == .bool(true) }.count.formatted()))
      values.append((l.t("已停用", "Disabled"), rows.filter { $0["enabled"] == .bool(false) }.count.formatted()))
    }
    return values
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if !error.isEmpty { Text(error).foregroundStyle(.orange) }
      if loaded && summaryMetrics.count > 1 {
        ListMetricStrip(metrics: summaryMetrics)
      }
      ForEach(rows, id: \.self) { row in
        VStack(alignment: .leading, spacing: 6) {
          Text(row["name"].string).font(.headline)
          if case .bool(let enabled) = row["enabled"] {
            ListStatus(text: enabled ? l.t("已启用", "Enabled") : l.t("已停用", "Disabled"),
              color: enabled ? .green : .secondary)
          }
          if !row["expires_at"].string.isEmpty {
            Text(l.t("到期 ", "Expires ") + listDate(row["expires_at"].string, locale: l)).font(.caption).foregroundStyle(
              .secondary)
          }
          HStack {
            WriteButton(api: api, title: l.t("编辑…", "Edit…"), icon: "pencil", resume: true) {
              editor = AccessTokenEditorItem(original: row)
            }.buttonStyle(.borderless)
            Menu(l.t("更多", "More"), systemImage: "ellipsis.circle") {
              Button(l.t("延长有效期…", "Refresh expiry…")) {
                pending = AccessTokenAction(row: row, action: "refresh")
              }
              Button(l.t("轮换密钥…", "Rotate secret…"), role: .destructive) {
                pending = AccessTokenAction(row: row, action: "rotate")
              }
            }.disabled(!api.allowWrites || busy)
            Spacer()
            if api.allowWrites {
              RowTrash(name: row["name"].string) {
                pending = AccessTokenAction(row: row, action: "delete")
              }.disabled(busy)
            }
          }
        }
      }
      if busy { ProgressView() }
      if rows.isEmpty && !busy && error.isEmpty {
        EmptyResource(title: l.t("没有服务令牌", "No service tokens"), systemImage: "key.horizontal") {
          WriteButton(api: api, title: l.t("添加服务令牌…", "Add service token…"), resume: true) {
            editor = AccessTokenEditorItem(original: nil)
          }
        }
      }
    }.navigationTitle(l.t("Access 服务令牌", "Access service tokens"))
      .navigationSubtitle(
        l.t("供自动化程序访问 Access 应用", "Authenticate automated clients to Access applications")
      )
      .task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: l.t("添加服务令牌…", "Add service token…"), resume: true) {
          editor = AccessTokenEditorItem(original: nil)
        }.disabled(busy)
      }
      .sheet(item: $editor) { item in
        AccessServiceTokenForm(api: api, draft: AccessServiceTokenDraft(original: item.original)) {
          verified in
          await load()
          if !verified {
            error = l.t("已提交，请刷新核对令牌设置", "Submitted. Refresh to check the token settings.")
          }
        }
      }
      .sheet(item: $issued, onDismiss: { issued = nil }) { item in
        NavigationStack {
          ServiceTokenSecret(value: item.value).toolbar {
            Button(l.t("完成", "Done")) { issued = nil }
          }
        }
      }
      .confirmationDialog(
        l.t("更改服务令牌？", "Change service token?"),
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        titleVisibility: .visible
      ) {
        if let pending {
          Button(
            actionTitle(pending.action), role: pending.action == "refresh" ? nil : .destructive
          ) { Task { await perform(pending) } }
        }
      } message: {
        if let pending {
          Text(
            pending.row["name"].string + "\n"
              + (pending.action == "rotate"
                ? l.t(
                  "旧密钥立即失效，需要在使用方配置新密钥",
                  "The previous secret expires immediately. Configure the new secret in every client."
                )
                : pending.action == "delete"
                  ? l.t("使用此令牌的程序将无法继续认证", "Clients using this token will no longer authenticate.")
                  : l.t("按现有有效期延长到期时间", "Extend expiration by the token’s configured duration.")))
        }
      }
  }
  private func actionTitle(_ action: String) -> String {
    switch action {
    case "delete": return l.t("删除", "Delete")
    case "rotate": return l.t("轮换密钥", "Rotate secret")
    default: return l.t("延长有效期", "Refresh expiry")
    }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      rows = try await service.list()
      loaded = true
      error = ""
    } catch { self.error = error.localizedDescription }
  }
  private func perform(_ change: AccessTokenAction) async {
    guard !busy else { return }
    busy = true
    pending = nil
    do {
      let result = try await service.perform(change.action, original: change.row)
      if !result["client_secret"].string.isEmpty { issued = AccessTokenSecretItem(value: result) }
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
}

private struct AccessTokenEditorItem: Identifiable {
  let id = UUID()
  let original: JSON?
}
private struct AccessTokenAction {
  let row: JSON
  let action: String
}
private struct AccessTokenSecretItem: Identifiable {
  let id = UUID()
  let value: JSON
}

private struct AccessServiceTokenForm: View {
  let api: API
  @State var draft: AccessServiceTokenDraft
  let refresh: (Bool) async -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var issued: JSON?
  @State private var busy = false
  @State private var error = ""
  @State private var confirm = false
  var body: some View {
    NavigationStack {
      Group {
        if let issued {
          ServiceTokenSecret(value: issued)
        } else {
          Form {
            ReadOnlyNotice(api: api)
            VStack(alignment: .leading, spacing: 5) {
              Text(l.t("服务令牌名称", "Service token name")).font(.caption).foregroundStyle(.secondary)
              TextField(l.t("服务令牌名称", "Service token name"), text: $draft.name)
            }
            Section {
              VStack(alignment: .leading, spacing: 5) {
                Text(l.t("有效期", "Duration")).font(.caption).foregroundStyle(.secondary)
                TextField(l.t("有效期", "Duration"), text: $draft.duration)
              }.textInputAutocapitalization(
                .never
              ).autocorrectionDisabled()
              Toggle(l.t("启用", "Enabled"), isOn: $draft.enabled)
            } footer: {
              Text(
                l.t(
                  "例如 24h、8760h；forever 表示永不过期",
                  "For example 24h or 8760h; forever means no expiration."))
            }
            Section(l.t("标签 JSON", "Tags JSON")) {
              TextEditor(text: $draft.tags).font(.body.monospaced()).frame(minHeight: 90)
                .autocorrectionDisabled()
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            if busy { ProgressView() }
          }
        }
      }.navigationTitle(l.t("服务令牌", "Service token"))
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(issued == nil ? l.t("取消", "Cancel") : l.t("完成", "Done")) { dismiss() }.disabled(
              busy)
          }
          if issued == nil {
            ToolbarItem(placement: .confirmationAction) {
              WriteButton(api: api, title: l.t("保存…", "Save…"), icon: "checkmark") {
                do {
                  _ = try draft.body()
                  confirm = true
                } catch { self.error = error.localizedDescription }
              }.disabled(busy)
            }
          }
        }
        .confirmationDialog(
          l.t("保存服务令牌？", "Save service token?"), isPresented: $confirm, titleVisibility: .visible
        ) {
          Button(l.t("保存", "Save")) { Task { await save() } }
        } message: {
          Text(
            draft.name + " · " + draft.duration + "\n"
              + (draft.enabled
                ? l.t("启用", "Enabled") : l.t("停用后将无法认证", "Disabled tokens cannot authenticate")))
        }
    }.interactiveDismissDisabled(busy).onDisappear { issued = nil }
  }
  private func save() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let (result, verified) = try await draft.save(api: api)
      await refresh(verified)
      if !result["client_secret"].string.isEmpty { issued = result } else { dismiss() }
    } catch { self.error = error.localizedDescription }
  }
}

private struct ServiceTokenSecret: View {
  let value: JSON
  @Environment(\.locale) private var l
  var body: some View {
    List {
      Section {
        Text(
          l.t("密钥仅本次显示，请自行保存到密码管理器", "This secret is shown once. Save it in your password manager.")
        )
        .foregroundStyle(.secondary)
        Text("CF-Access-Client-ID").font(.caption).foregroundStyle(.secondary)
        Text(value["client_id"].string).font(.callout.monospaced()).textSelection(.enabled)
          .privacySensitive()
        Text("CF-Access-Client-Secret").font(.caption).foregroundStyle(.secondary)
        Text(value["client_secret"].string).font(.callout.monospaced()).textSelection(.enabled)
          .privacySensitive()
      }
    }.navigationTitle(l.t("新服务密钥", "New service secret"))
  }
}
