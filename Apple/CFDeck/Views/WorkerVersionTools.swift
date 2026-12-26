import SwiftUI
import UniformTypeIdentifiers

struct WorkerVersionTools: View {
  let store: WorkerVersions
  let changed: () -> Void
  @Environment(\.locale) private var l
  @State private var latest: JSON?
  @State private var loaded = false
  @State private var busy = false
  @State private var importing = false
  @State private var module: Data?
  @State private var filename = ""
  @State private var message = ""
  @State private var variable: Variable?
  @State private var confirm = false
  @State private var error: String?
  @State private var status = ""

  private struct Variable: Identifiable {
    let id = UUID()
    let name: String
    let value: String
  }

  var body: some View {
    Form {
      ReadOnlyNotice(api: store.api)
      if busy { ProgressView() }
      if let error {
        Text(error).foregroundStyle(.red)
        Button(l.t("重新读取", "Reload")) { Task { await load() } }
      }
      if !status.isEmpty { Text(status).foregroundStyle(.green).textSelection(.enabled) }
      if loaded {
        if let latest {
          ListMetricStrip(metrics: [
            (l.t("绑定", "Bindings"), latest["env"].fields.count.formatted()),
            (
              l.t("文本变量", "Text variables"),
              latest["env"].fields.values.filter { $0["type"] == "plain_text" }.count.formatted()
            ),
          ])
        }
        Section {
          if let latest {
            LabeledContent(l.t("最新版本", "Latest version"), value: latest["id"].string)
              .font(.footnote.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(
                .enabled)
            let created = latest["metadata"]["created_on"].string
            if !created.isEmpty {
              LabeledContent(l.t("创建时间", "Created"), value: listDate(created, locale: l))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }
          WriteButton(
            api: store.api, title: l.t("选择 JavaScript 模块…", "Choose JavaScript module…"),
            icon: "doc", resume: true
          ) { importing = true }
          if module != nil {
            Text(filename).lineLimit(2)
            TextField(l.t("版本说明（可选）", "Version message (optional)"), text: $message)
            WriteButton(
              api: store.api, title: l.t("创建版本…", "Create version…"), icon: "arrow.up.doc"
            ) { confirm = true }
          }
        } footer: {
          Text(
            l.t(
              "支持单个 ES 模块。版本保存后不会接收生产流量，请到「版本」单独部署。",
              "Single ES modules only. Deploy separately from Versions to start serving traffic."))
        }
        if let latest {
          Section {
            ForEach(latest["env"].fields.keys.sorted(), id: \.self) { key in
              let value = latest["env"][key]
              if value["type"] == "plain_text" {
                Button {
                  variable = Variable(name: key, value: value["text"].string)
                } label: {
                  HStack {
                    Text(key).monospaced()
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                  }
                }
              } else {
                LabeledContent(key, value: bindingType(value["type"].string)).foregroundStyle(
                  .secondary)
              }
            }
            WriteButton(api: store.api, title: l.t("添加文本变量…", "Add text variable…"), resume: true) {
              variable = Variable(name: "", value: "")
            }
          } header: {
            Text(l.t("最新版本的绑定", "Bindings in the latest version"))
          } footer: {
            Text(
              l.t(
                "修改文本变量会创建一个新版本。加密变量请在「加密变量」中管理。",
                "Changing text variables creates a new version. Manage secrets under Secrets."))
          }
        }
      }
    }
    .disabled(busy)
    .navigationTitle(l.t("新版本与变量", "Versions & variables"))
    .navigationSubtitle(
      l.t("上传模块或修改文本变量以创建版本", "Create a version from a module or text variable change")
    )
    .task { await load() }
    .refreshable { await load() }
    .fileImporter(
      isPresented: $importing,
      allowedContentTypes: [.javaScript, UTType(filenameExtension: "mjs") ?? .sourceCode]
    ) { result in
      do {
        let url = try result.get()
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 10 * 1024 * 1024 + 1) ?? Data()
        _ = try WorkerVersions.moduleBody(data: data, message: message, expected: latest)
        module = data
        filename = url.lastPathComponent
        error = nil
      } catch {
        module = nil
        self.error = error.localizedDescription
      }
    }
    .alert(l.t("创建未部署版本？", "Create an undeployed version?"), isPresented: $confirm) {
      Button(l.t("取消", "Cancel"), role: .cancel) {}
      Button(l.t("创建版本", "Create version")) { Task { await upload() } }
    } message: {
      Text(store.name + "\n" + filename)
    }
    .sheet(item: $variable) { item in
      if let latest {
        WorkerVariableEditor(
          store: store, latest: latest, originalName: item.name, name: item.name, value: item.value
        ) { saved in
          accept(saved)
        }
      }
    }
  }

  private func bindingType(_ type: String) -> String {
    switch type {
    case "secret_text": return l.t("加密变量", "Secret")
    case "kv_namespace": return "KV"
    case "r2_bucket": return l.t("R2 存储桶", "R2 bucket")
    case "d1": return "D1"
    case "service": return l.t("服务绑定", "Service binding")
    case "durable_object_namespace": return "Durable Object"
    case "queue": return l.t("消息队列", "Queue")
    case "ai": return "Workers AI"
    case "assets": return l.t("静态资源", "Static assets")
    default: return type
    }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      latest = try await store.latest()
      loaded = true
      module = nil
      status = ""
      error = nil
    } catch {
      loaded = false
      self.error = error.localizedDescription
    }
  }
  private func accept(_ saved: JSON) {
    latest = saved
    module = nil
    message = ""
    error = nil
    status = l.t("已创建，尚未部署", "Created, not deployed") + " · " + String(saved["id"].string.prefix(8))
    changed()
  }
  private func upload() async {
    guard let module, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let body = try WorkerVersions.moduleBody(data: module, message: message, expected: latest)
      accept(try await store.create(expected: latest, body: body))
    } catch { self.error = error.localizedDescription }
  }
}

private struct WorkerVariableEditor: View {
  let store: WorkerVersions
  let latest: JSON
  let originalName: String
  @State var name: String
  @State var value: String
  let saved: (JSON) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var l
  @State private var removing = false
  @State private var confirming = false
  @State private var busy = false
  @State private var error: String?
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: store.api)
        Section(l.t("变量名", "Variable name")) {
          TextField("APP_ENV", text: $name).disabled(!originalName.isEmpty)
        }
        Section(l.t("文本值", "Text value")) {
          TextField(l.t("变量值", "Value"), text: $value, axis: .vertical)
        }
        if let error { Text(error).foregroundStyle(.red) }
        if !originalName.isEmpty {
          WriteButton(api: store.api, title: l.t("删除变量…", "Delete variable…"), icon: "trash") {
            removing = true
            confirming = true
          }
        }
      }
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .navigationTitle(l.t("文本变量", "Text variable"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          WriteButton(api: store.api, title: l.t("保存", "Save"), icon: "checkmark") {
            removing = false
            confirming = true
          }.labelStyle(.titleOnly)
        }
      }
      .disabled(busy)
      .alert(
        removing ? l.t("删除变量？", "Delete variable?") : l.t("保存变量？", "Save variable?"),
        isPresented: $confirming
      ) {
        Button(l.t("取消", "Cancel"), role: .cancel) {}
        Button(l.t("创建版本", "Create version"), role: removing ? .destructive : nil) {
          Task { await save() }
        }
      } message: {
        Text(
          store.name + " · " + name + "\n"
            + l.t("将创建未部署版本，线上流量保持不变。", "The new version will remain undeployed."))
      }
    }.interactiveDismissDisabled(busy)
  }
  private func save() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let body = try WorkerVersions.variablePatch(
        name.trimmed, text: removing ? nil : value, expected: latest, adding: originalName.isEmpty)
      saved(try await store.create(expected: latest, body: body))
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
