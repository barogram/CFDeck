import SwiftUI

struct ResourceEditor: View {
  let endpoint: Endpoint
  let row: JSON?
  let onSaved: () -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var draft: ResourceDraft
  @State private var busy = false
  @State private var confirmed = false
  @State private var review = false
  @State private var payload: JSON = .null
  @State private var error: String?
  init(endpoint: Endpoint, row: JSON?, onSaved: @escaping () -> Void) {
    self.endpoint = endpoint
    self.row = row
    self.onSaved = onSaved
    _draft = State(
      initialValue: ResourceDraft(kind: endpoint.kind, row: row, accountID: endpoint.api.accountID))
  }
  private var english: Bool { locale.identifier.hasPrefix("en") }
  private func text(_ zh: String, _ en: String) -> String { english ? en : zh }
  var body: some View {
    NavigationStack {
      Form {
        if !endpoint.api.allowWrites {
          Text(
            text("此凭证只读，请先在账户设置中允许修改", "Read-only credential. Enable changes in account settings")
          ).foregroundStyle(.secondary)
        }
        ForEach(draft.fields) { field in
          input(field).disabled(busy || !endpoint.api.allowWrites || field.immutable)
        }
        if endpoint.kind == .secrets {
          Text(
            text(
              "旧密钥值不会返回。保存会替换此变量，请填写新值",
              "Existing secret values cannot be retrieved. Saving replaces this binding with the new value"
            )
          ).font(.caption).foregroundStyle(.secondary)
        }
        if endpoint.kind == .bucketDomains {
          Text(
            text(
              "启用域名会公开此桶下可访问的对象，请核对存储桶和域名",
              "Enabling this domain exposes bucket objects. Review the bucket and hostname")
          ).font(.caption).foregroundStyle(.orange)
        }
        if endpoint.kind == .registrar {
          Text(text("自动续费开启后可能按注册服务商价格扣费", "Auto renewal can incur registrar charges")).font(
            .caption
          ).foregroundStyle(.secondary)
        }
        if review {
          Section(text("核对提交内容", "Review changes")) {
            Text(
              endpoint.kind == .secrets
                ? payload["name"].string + " · ••••" : payload.redacted.pretty
            ).font(.caption.monospaced()).textSelection(.enabled)
            Toggle(text("确认保存以上修改", "Confirm the changes above"), isOn: $confirmed)
          }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(
        (row == nil ? text("添加", "Add ") : text("编辑", "Edit "))
          + (english ? endpoint.kind.label.1 : endpoint.kind.label.0)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(text("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(review ? text("保存", "Save") : text("继续", "Continue")) {
            if review {
              Task { await save() }
            } else {
              do {
                payload = try draft.payload()
                review = true
                error = nil
              } catch { self.error = error.localizedDescription }
            }
          }.disabled(busy || !endpoint.api.allowWrites || (review && !confirmed))
        }
      }
      .overlay { if busy { ProgressView() } }
    }
  }
  @ViewBuilder private func input(_ field: DraftField) -> some View {
    let label = english ? field.en : field.zh
    let binding = Binding<String>(
      get: { draft.values[field.key] ?? "" },
      set: {
        draft.set(field.key, $0)
        review = false
        confirmed = false
      })
    switch field.type {
    case .toggle:
      Toggle(
        label,
        isOn: Binding(
          get: { draft.values[field.key] == "true" },
          set: {
            draft.set(field.key, $0 ? "true" : "false")
            review = false
            confirmed = false
          }))
    case .choice(let options):
      Picker(label, selection: binding) {
        ForEach(options, id: \.self) { Text($0.isEmpty ? text("自动", "Automatic") : $0).tag($0) }
      }
    case .secret:
      SecureField(label, text: binding).textInputAutocapitalization(.never).autocorrectionDisabled()
    case .jsonArray, .jsonObject:
      Section(label) {
        TextEditor(text: binding).font(.system(.caption, design: .monospaced)).frame(minHeight: 130)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
      }
    case .integer: TextField(label, text: binding).keyboardType(.numberPad)
    default:
      TextField(label, text: binding).textInputAutocapitalization(.never).autocorrectionDisabled()
    }
  }
  @MainActor private func save() async {
    guard endpoint.api.allowWrites, confirmed, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let current = try draft.payload()
      guard current == payload else {
        review = false
        confirmed = false
        throw DeckError.conflict
      }
      try await endpoint.change(row, payload: payload)
      onSaved()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
