import SwiftUI

struct WorkerManagement: View {
  let api: API
  let script: String
  @Environment(\.locale) private var l
  private var controls: WorkerControls { WorkerControls(api: api, script: script) }
  var body: some View {
    Section(l.t("运行与发布", "Runtime & release")) {
      NavigationLink(l.t("定时触发器", "Cron triggers")) { WorkerSchedules(controls: controls) }
      NavigationLink(l.t("workers.dev 与预览地址", "workers.dev & preview URLs")) {
        WorkerAccess(controls: controls)
      }
      NavigationLink(l.t("脚本设置与绑定", "Script settings & bindings")) {
        WorkerScriptSettings(controls: controls)
      }
      NavigationLink(l.t("分流部署…", "Split traffic…")) { WorkerTraffic(controls: controls) }
    }
  }
}

private struct WorkerSchedules: View {
  let controls: WorkerControls
  @Environment(\.locale) private var l
  @State private var snapshot: JSON?
  @State private var expressions: [String] = []
  @State private var error: String?
  @State private var busy = false
  @State private var confirm = false
  private var changed: Bool {
    guard let snapshot else { return false }
    return snapshot.items.map { $0["cron"].string } != expressions.map(\.trimmed)
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      if snapshot != nil {
        ListMetricStrip(metrics: [
          (l.t("触发器", "Triggers"), expressions.count.formatted()),
          (l.t("变更", "Changes"), changed ? l.t("未保存", "Unsaved") : l.t("已保存", "Saved")),
        ])
      }
      Section {
        ForEach(expressions.indices, id: \.self) { index in
          HStack {
            TextField("*/30 * * * *", text: $expressions[index])
              .font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
              .disabled(!controls.api.allowWrites)
            WriteButton(
              api: controls.api, title: l.t("移除触发器", "Remove trigger"), icon: "minus.circle.fill"
            ) {
              expressions.remove(at: index)
            }.buttonStyle(.borderless).foregroundStyle(.red)
          }
        }
        if expressions.isEmpty && snapshot != nil {
          EmptyResource(title: l.t("未设置触发器", "No triggers configured"), systemImage: "clock") {
            WriteButton(api: controls.api, title: l.t("添加触发器…", "Add trigger…"), resume: true) {
              expressions.append("")
            }
          }
        }
      } header: {
        Text("Cron · UTC")
      } footer: {
        Text(
          l.t(
            "每条表达式为分钟、小时、日、月、星期五段，按 UTC 执行。触发器变更可能需要数分钟传播。",
            "Five fields represent minute, hour, day, month and weekday in UTC. Changes can take several minutes to propagate."
          ))
      }
      if snapshot != nil {
        Section {
          WriteButton(api: controls.api, title: l.t("保存触发器…", "Save triggers…"), icon: "checkmark")
          { confirm = true }
          .disabled(!changed || busy)
        }
      }
      if busy { ProgressView() }
    }.disabled(busy)
      .navigationTitle(l.t("定时触发器", "Cron triggers"))
      .navigationSubtitle(l.t("按 UTC 定时运行 Worker", "Run this Worker on a UTC schedule"))
      .toolbar {
        WriteButton(api: controls.api, title: l.t("添加触发器…", "Add trigger…"), resume: true) {
          expressions.append("")
        }
        .disabled(busy || snapshot == nil)
        Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
          .disabled(busy)
      }
      .task { await load() }
      .confirmationDialog(
        l.t("更新定时触发器", "Update Cron triggers"), isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(l.t("保存", "Save"), role: expressions.isEmpty ? .destructive : nil) {
          Task { await save() }
        }
      } message: {
        Text(
          expressions.isEmpty
            ? l.t("将删除此 Worker 的全部定时触发器", "Removes all Cron triggers for this Worker")
            : expressions.map(\.trimmed).joined(separator: "\n"))
      }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let value = try await controls.schedules()
      expressions = value.items.map { $0["cron"].string }
      snapshot = value
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func save() async {
    guard !busy, let snapshot else { return }
    busy = true
    defer { busy = false }
    do {
      try await controls.saveSchedules(expected: snapshot, expressions: expressions)
      let value = try await controls.schedules()
      self.snapshot = value
      expressions = value.items.map { $0["cron"].string }
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

private struct WorkerAccess: View {
  let controls: WorkerControls
  @Environment(\.locale) private var l
  @State private var snapshot: JSON?
  @State private var enabled = false
  @State private var previews = false
  @State private var error: String?
  @State private var busy = false
  @State private var confirm = false
  private var accessSummary: String {
    let on = l.t("开启", "On")
    let off = l.t("关闭", "Off")
    let previewLabel = l.t("预览地址", "Preview URLs")
    return "workers.dev · \(enabled ? on : off)\n\(previewLabel) · \(previews ? on : off)"
  }

  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      if let snapshot {
        Section {
          Toggle(l.t("启用 workers.dev", "Enable workers.dev"), isOn: $enabled)
          Toggle(l.t("启用预览地址", "Enable preview URLs"), isOn: $previews)
        } footer: {
          Text(
            l.t(
              "启用后可通过 Cloudflare 分配的 workers.dev 地址公开访问 Worker 或版本预览",
              "Enables public access through Cloudflare workers.dev or version preview URLs"))
        }.disabled(!controls.api.allowWrites || busy)
        WriteButton(
          api: controls.api, title: l.t("保存访问设置…", "Save access settings…"), icon: "checkmark"
        ) { confirm = true }.disabled(
          busy
            || (snapshot["enabled"] == .bool(enabled)
              && snapshot["previews_enabled"] == .bool(previews))
        )
      }
      if busy { ProgressView() }
    }.navigationTitle(l.t("访问设置", "Access settings"))
      .navigationSubtitle(
        l.t("workers.dev 与版本预览的公开访问", "Public access through workers.dev and version previews")
      )
      .toolbar {
        Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
          .disabled(busy)
      }
      .task { await load() }
      .confirmationDialog(
        l.t("更新公开访问", "Update public access"), isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(l.t("保存", "Save")) { Task { await save() } }
      } message: {
        Text(verbatim: accessSummary)
      }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let value = try await controls.subdomain()
      enabled = value["enabled"] == .bool(true)
      previews = value["previews_enabled"] == .bool(true)
      snapshot = value
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func save() async {
    guard !busy, let snapshot else { return }
    busy = true
    defer { busy = false }
    do {
      try await controls.saveSubdomain(expected: snapshot, enabled: enabled, previews: previews)
      self.snapshot = try await controls.subdomain()
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

private struct WorkerScriptSettings: View {
  let controls: WorkerControls
  @Environment(\.locale) private var l
  @State private var snapshot: JSON?
  @State private var version: JSON?
  @State private var logpush = false
  @State private var observability = false
  @State private var tags = ""
  @State private var error: String?
  @State private var bindingsError: String?
  @State private var busy = false
  @State private var confirm = false
  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      if let snapshot {
        Section {
          Toggle("Logpush", isOn: $logpush)
          Toggle(l.t("启用可观测性", "Enable observability"), isOn: $observability)
          TextField(l.t("标签，每行一个", "Tags, one per line"), text: $tags, axis: .vertical)
            .textInputAutocapitalization(.never).autocorrectionDisabled().lineLimit(2...10)
        } footer: {
          Text(
            l.t(
              "Logpush 需要相应套餐和日志目的地。最多 10 个标签。",
              "Logpush requires an eligible plan and log destination. Up to 10 tags."))
        }.disabled(!controls.api.allowWrites || busy)
        WriteButton(
          api: controls.api, title: l.t("保存脚本设置…", "Save script settings…"), icon: "checkmark"
        ) { confirm = true }.disabled(
          busy
            || (try? WorkerControls.settingsBody(
              expected: snapshot, logpush: logpush, tags: tags, observability: observability
            )
            .fields.isEmpty) == true
        )
        if snapshot["observability"] != .null {
          Section(l.t("可观测性", "Observability")) {
            LabeledContent(
              l.t("启用状态", "Enabled"),
              value: snapshot["observability"]["enabled"] == .bool(true)
                ? l.t("已启用", "Enabled") : l.t("已关闭", "Disabled"))
            if snapshot["observability"]["head_sampling_rate"] != .null {
              LabeledContent(
                l.t("采样率", "Sampling rate"),
                value: snapshot["observability"]["head_sampling_rate"].string)
            }
          }
        }
      }
      Section(l.t("版本设置与绑定", "Version settings & bindings")) {
        if let bindingsError { Text(bindingsError).foregroundStyle(.secondary) }
        if let version {
          ListMetricStrip(metrics: [
            (l.t("资源绑定", "Bindings"), version["bindings"].items.count.formatted()),
            (
              l.t("兼容标志", "Compatibility flags"),
              version["compatibility_flags"].items.count.formatted()
            ),
          ])
          if version["compatibility_date"] != .null {
            LabeledContent(
              l.t("兼容日期", "Compatibility date"), value: version["compatibility_date"].string)
          }
          if !version["compatibility_flags"].items.isEmpty {
            LabeledContent(
              l.t("兼容标志", "Compatibility flags"),
              value: version["compatibility_flags"].items.map(\.string).joined(separator: ", "))
          }
          ForEach(Array(version["bindings"].items.enumerated()), id: \.offset) { _, binding in
            LabeledContent(binding["name"].string, value: binding["type"].string)
          }
          if version["bindings"].items.isEmpty {
            Text(l.t("没有资源绑定", "No resource bindings")).foregroundStyle(.secondary)
          }
        }
      }
      if busy { ProgressView() }
    }.navigationTitle(l.t("脚本设置与绑定", "Script settings & bindings"))
      .navigationSubtitle(l.t("日志、可观测性与版本配置", "Logging, observability and version configuration"))
      .toolbar {
        Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
          .disabled(busy)
      }
      .task { await load() }
      .confirmationDialog(
        l.t("更新脚本设置", "Update script settings"), isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(l.t("保存", "Save")) { Task { await save() } }
      } message: {
        Text(
          l.t(
            "更改 Logpush、可观测性与标签。日志和观测可能消耗额度或产生费用。",
            "Updates Logpush, observability and tags. Logging and observability may consume quota or incur charges."
          ))
      }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let value = try await controls.settings()
      logpush = value["logpush"] == .bool(true)
      observability = value["observability"]["enabled"] == .bool(true)
      tags = value["tags"].items.map(\.string).joined(separator: "\n")
      snapshot = value
      error = nil
    } catch { self.error = error.localizedDescription }
    do {
      version = try await controls.versionSettings()
      bindingsError = nil
    } catch {
      bindingsError = error.localizedDescription
      version = nil
    }
  }
  @MainActor private func save() async {
    guard !busy, let snapshot else { return }
    busy = true
    defer { busy = false }
    do {
      let body = try WorkerControls.settingsBody(
        expected: snapshot, logpush: logpush, tags: tags, observability: observability)
      try await controls.saveSettings(expected: snapshot, body: body)
      self.snapshot = try await controls.settings()
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

private struct WorkerTraffic: View {
  let controls: WorkerControls
  @Environment(\.locale) private var l
  @State private var versions: [JSON] = []
  @State private var snapshot: JSON?
  @State private var first = ""
  @State private var second = ""
  @State private var percentage = 10.0
  @State private var message = ""
  @State private var error: String?
  @State private var busy = false
  @State private var confirm = false
  private var payload: JSON? {
    try? WorkerControls.trafficBody(
      first: first, second: second, percentage: Int(percentage), message: message)
  }
  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      if let snapshot {
        ListMetricStrip(metrics: [
          (l.t("可选版本", "Available versions"), versions.count.formatted()),
          (l.t("生产版本", "Live versions"), snapshot["versions"].items.count.formatted()),
        ])
        Section(l.t("当前生产流量", "Current production traffic")) {
          ForEach(snapshot["versions"].items, id: \.self) { entry in
            LabeledContent(entry["version_id"].string, value: entry["percentage"].string + "%")
              .font(.caption.monospaced()).textSelection(.enabled)
          }
        }
      }
      if !versions.isEmpty {
        Section {
          versionPicker(l.t("版本 A", "Version A"), selection: $first)
          versionPicker(l.t("版本 B", "Version B"), selection: $second)
          LabeledContent(l.t("版本 A 流量", "Version A traffic"), value: "\(Int(percentage))%")
          Slider(value: $percentage, in: 1...99, step: 1)
            .disabled(!controls.api.allowWrites)
          LabeledContent(l.t("版本 B 流量", "Version B traffic"), value: "\(100 - Int(percentage))%")
          TextField(l.t("部署说明", "Deployment message"), text: $message)
          WriteButton(
            api: controls.api, title: l.t("部署流量分配…", "Deploy traffic allocation…"),
            icon: "arrow.triangle.branch"
          ) { confirm = true }
          .disabled(payload == nil || snapshot == nil)
        } footer: {
          Text(
            l.t(
              "保存后立即影响生产请求。涉及 Durable Objects 的不兼容版本可能无法分流。",
              "Saving changes production requests. Incompatible Durable Objects versions may not support split traffic."
            ))
        }.disabled(busy)
      } else if !busy && error == nil {
        Text(l.t("至少需要两个已上传版本", "Upload at least two versions first")).foregroundStyle(.secondary)
      }
      if busy { ProgressView() }
    }.navigationTitle(l.t("分流部署", "Split traffic"))
      .navigationSubtitle(l.t("在两个版本间分配生产流量", "Allocate production traffic between two versions"))
      .toolbar {
        Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
          .disabled(busy)
      }
      .task { await load() }
      .confirmationDialog(
        l.t("更改生产流量", "Change production traffic"), isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(l.t("部署", "Deploy"), role: .destructive) { Task { await save() } }
      } message: {
        Text("\(first) · \(Int(percentage))%\n\(second) · \(100 - Int(percentage))%")
      }
  }
  private func versionPicker(_ title: String, selection: Binding<String>) -> some View {
    Picker(title, selection: selection) {
      Text(l.t("选择版本", "Choose version")).tag("")
      ForEach(versions, id: \.self) { version in
        Text(
          version["metadata"]["annotations"]["workers/tag"].string.isEmpty
            ? version["id"].string
            : version["metadata"]["annotations"]["workers/tag"].string + " · "
              + String(version["id"].string.prefix(8))
        )
        .tag(version["id"].string)
      }
    }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      snapshot = try await controls.latestDeployment()
      let endpoint = Endpoint(.versions, api: controls.api, parent: controls.script)
      var rows: [JSON] = []
      var page = 1
      while true {
        let result = try await endpoint.page(page)
        rows += result.rows
        if !result.more { break }
        page += 1
        guard page <= 100 else {
          throw DeckError("版本数量过多，请通过控制台选择", "Too many versions. Select through the dashboard")
        }
      }
      versions = rows
      error = nil
    } catch {
      self.error = error.localizedDescription
      snapshot = nil
    }
  }
  @MainActor private func save() async {
    guard !busy, let snapshot, let payload else { return }
    busy = true
    defer { busy = false }
    do {
      try await controls.deploy(expected: snapshot, body: payload)
      self.snapshot = try await controls.latestDeployment()
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}
