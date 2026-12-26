import SwiftUI

struct ResourceEditor: View {
  let endpoint: Endpoint
  let row: JSON?
  let onSaved: () -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var draft: ResourceDraft
  @State private var busy = false
  @State private var review = false
  @State private var payload: JSON = .null
  @State private var error: String?
  @State private var receipt: String?
  init(endpoint: Endpoint, row: JSON?, onSaved: @escaping () -> Void) {
    self.endpoint = endpoint
    self.row = row
    self.onSaved = onSaved
    var initial = ResourceDraft(kind: endpoint.kind, row: row, accountID: endpoint.api.accountID)
    if row == nil, endpoint.kind == .workerDomains, let service = endpoint.query["service"] {
      initial.set("service", service)
    }
    _draft = State(initialValue: initial)
  }
  private func text(_ zh: String, _ en: String) -> String { locale.t(zh, en) }
  private var title: String {
    let label = endpoint.kind.singular
    return (row == nil ? text("添加", "Add ") : text("编辑", "Edit ")) + text(label.0, label.1)
  }
  private var summary: String {
    var lines: [String] = []
    if let row { lines.append(endpoint.kind.title(row)) }
    for field in draft.fields {
      let value = payload[field.key]
      guard payload.fields[field.key] != nil, row?[field.key] != value else { continue }
      let label = text(field.zh, field.en)
      let detail: String
      switch field.type {
      case .secret: detail = "••••"
      case .toggle: detail = value == .bool(true) ? text("开启", "On") : text("关闭", "Off")
      case .jsonArray, .jsonObject:
        detail =
          value.fields.isEmpty && value.items.isEmpty ? text("清空", "Clear") : text("已修改", "Changed")
      case .tags:
        detail =
          value.items.isEmpty
          ? text("清空", "Clear") : value.items.map(\.string).joined(separator: ", ")
      default: detail = value == .null ? text("移除", "Remove") : value.string
      }
      lines.append(label + " · " + String(detail.prefix(160)))
    }
    if endpoint.kind == .logs, let row { lines.append(row["id"].string) }
    if row != nil && payload["name"] != .null && endpoint.kind == .workers {
      lines.append(
        text(
          "改名会影响使用旧名称的 workers.dev 地址和部署配置。",
          "Check workers.dev URLs and deployment settings that use the old name."))
    }
    if endpoint.kind == .registrar && payload["auto_renew"] == .bool(true) {
      lines.append(text("自动续费可能产生费用。", "Automatic renewal may incur charges."))
    }
    if endpoint.kind == .bucketDomains && payload["enabled"] == .bool(true) {
      lines.append(text("此域名将公开提供桶内对象。", "This domain will serve bucket objects publicly."))
    }
    return lines.joined(separator: "\n")
  }
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: endpoint.api)
        ForEach(draft.fields) { field in
          input(field).disabled(busy || !endpoint.api.allowWrites || field.immutable)
        }
        if endpoint.kind == .secrets {
          Text(
            text("旧密钥不可见。保存将替换此变量。", "Existing secrets are hidden. Saving replaces this binding.")
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if endpoint.kind == .workerRoutes {
          Text(
            text(
              "脚本名称留空时，匹配的请求会绕过 Worker。",
              "Leave the script name blank to bypass Workers on this route.")
          )
          .font(.footnote).foregroundStyle(.secondary)
        }
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(text("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(text("保存", "Save")) {
            do {
              payload = try draft.payload()
              review = true
            } catch { self.error = error.localizedDescription }
          }.disabled(busy || !endpoint.api.allowWrites)
            .accessibilityIdentifier("saveResource")
        }
      }
      .overlay { if busy { ProgressView() } }
      .alert(text("保存修改？", "Save changes?"), isPresented: $review) {
        Button(text("取消", "Cancel"), role: .cancel) {}
        Button(text("确认保存", "Confirm save")) { Task { await save() } }
      } message: {
        Text(summary)
      }
      .alert(
        text("未能保存", "Couldn’t save"),
        isPresented: Binding(
          get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button(text("好", "OK"), role: .cancel) {}
      } message: {
        Text(error ?? "")
      }
      .alert(
        text("已提交", "Submitted"),
        isPresented: Binding(
          get: { receipt != nil }, set: { if !$0 { receipt = nil } })
      ) {
        Button(text("完成", "Done")) { finish() }
      } message: {
        Text(receipt ?? "")
      }
    }
    .interactiveDismissDisabled(busy)
  }
  @ViewBuilder private func input(_ field: DraftField) -> some View {
    let label = text(field.zh, field.en)
    let binding = Binding<String>(
      get: { draft.values[field.key] ?? "" },
      set: { draft.set(field.key, $0) })
    switch field.type {
    case .toggle:
      Toggle(
        label,
        isOn: Binding(
          get: { binding.wrappedValue == "true" },
          set: { binding.wrappedValue = $0 ? "true" : "false" }))
    case .choice(let options):
      Picker(label, selection: binding) {
        ForEach(options, id: \.self) { Text(option($0)).tag($0) }
      }
    case .jsonArray, .jsonObject:
      if endpoint.kind == .workers && field.key == "observability" {
        Toggle(
          text("可观测性", "Observability"),
          isOn: Binding(
            get: {
              (try? JSON(data: Data(binding.wrappedValue.utf8)))?["enabled"] == .bool(true)
            },
            set: { enabled in
              do {
                var value: JSON =
                  binding.wrappedValue.isEmpty
                  ? [:] : try JSON(data: Data(binding.wrappedValue.utf8))
                guard case .object = value else { throw DeckError.unexpected }
                value["enabled"] = .bool(enabled)
                binding.wrappedValue = value.pretty
              } catch { self.error = text("请先检查可观测性 JSON", "Check the observability JSON first.") }
            }))
      }
      DisclosureGroup(label) {
        TextEditor(text: binding).font(.system(.callout, design: .monospaced)).frame(minHeight: 160)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .accessibilityLabel(label)
      }
    default:
      VStack(alignment: .leading, spacing: 5) {
        Text(label).font(.subheadline).foregroundStyle(.secondary)
        Group {
          if field.type == .secret {
            SecureField(label, text: binding)
          } else if field.type == .tags {
            TextField(label, text: binding, axis: .vertical).lineLimit(1...8)
          } else {
            TextField(label, text: binding).keyboardType(
              field.type == .integer ? .numberPad : .default)
          }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .accessibilityLabel(label).accessibilityIdentifier("resource." + field.key)
      }.padding(.vertical, 3)
    }
  }
  private func option(_ value: String) -> String {
    switch value {
    case "": return text("自动", "Automatic")
    case "full": return text("完整托管", "Full")
    case "partial": return text("部分托管", "Partial")
    case "secondary": return text("辅助 DNS", "Secondary DNS")
    case "Standard": return text("标准存储", "Standard")
    case "InfrequentAccess": return text("低频访问", "Infrequent Access")
    case "fixed": return text("固定窗口", "Fixed window")
    case "sliding": return text("滑动窗口", "Sliding window")
    default: return value
    }
  }
  private func finish() {
    onSaved()
    dismiss()
  }
  @MainActor private func save() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      guard try draft.payload() == payload else { throw DeckError.conflict }
      let result = try await endpoint.change(row, payload: payload)
      if let note = result { receipt = note.localizedDescription } else { finish() }
    } catch { self.error = error.localizedDescription }
  }
}
