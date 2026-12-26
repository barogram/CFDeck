import SwiftUI

struct PagesManagement: View {
  let api: API
  let project: String
  var deployment: JSON?
  @Environment(\.locale) private var l
  private var controls: PagesControls { PagesControls(api: api, project: project) }
  var body: some View {
    Section(l.t("项目管理", "Project management")) {
      if let deployment {
        NavigationLink(l.t("部署日志与阶段", "Deployment logs & stages")) {
          PagesDeploymentLogs(controls: controls, deployment: deployment)
        }
      } else {
        NavigationLink(l.t("环境变量与密钥", "Environment variables & secrets")) {
          PagesVariables(controls: controls)
        }
        NavigationLink(l.t("资源绑定", "Resource bindings")) {
          PagesBindings(controls: controls)
        }
        NavigationLink(l.t("Functions 兼容性", "Functions compatibility")) {
          PagesFunctionsSettings(controls: controls)
        }
        NavigationLink(l.t("构建与部署设置", "Build & deployment settings")) {
          PagesBuildSettings(controls: controls)
        }
      }
    }
  }
}

private struct PagesVariableItem: Identifiable {
  let name: String
  let value: JSON
  let creating: Bool
  var id: String { name }
}

private struct PagesVariables: View {
  let controls: PagesControls
  @Environment(\.locale) private var l
  @State private var environment = PagesEnvironment.production
  @State private var project: JSON?
  @State private var error: String?
  @State private var editor: PagesVariableItem?
  @State private var busy = false
  private var variables: [String: JSON] {
    guard let project else { return [:] }
    return (try? PagesControls.variables(project, environment: environment)) ?? [:]
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: controls.api)
      Section {
        Picker(l.t("部署环境", "Deployment environment"), selection: $environment) {
          Text(l.t("生产", "Production")).tag(PagesEnvironment.production)
          Text(l.t("预览", "Preview")).tag(PagesEnvironment.preview)
        }.pickerStyle(.segmented)
      }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(l.t("重试", "Retry")) { Task { await load() } }
        }
      }
      if busy { ProgressView() }
      if project != nil && error == nil {
        ListMetricStrip(metrics: [
          (l.t("变量", "Variables"), variables.count.formatted()),
          (
            l.t("文本", "Text"),
            variables.values.filter { $0["type"].string == "plain_text" }.count.formatted()
          ),
          (
            l.t("密钥", "Secrets"),
            variables.values.filter { $0["type"].string == "secret_text" }.count.formatted()
          ),
        ])
        Section {
          ForEach(variables.keys.sorted(), id: \.self) { name in
            let value = variables[name] ?? .null
            Button {
              editor = PagesVariableItem(name: name, value: value, creating: false)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 4) {
                  Text(name).font(.body.monospaced()).foregroundStyle(.primary)
                  Text(
                    value["type"].string == "secret_text"
                      ? l.t("密钥", "Secret") : l.t("文本变量", "Text variable")
                  )
                  .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
              }
            }
          }
          if variables.isEmpty {
            EmptyResource(
              title: l.t("未配置变量", "No variables configured"), systemImage: "curlybraces"
            ) {
              WriteButton(api: controls.api, title: l.t("添加变量…", "Add variable…"), resume: true) {
                editor = PagesVariableItem(name: "", value: .null, creating: true)
              }.disabled(busy)
            }
          }
        }
      }
    }
    .navigationTitle(l.t("环境变量与密钥", "Environment variables & secrets"))
    .navigationSubtitle(
      l.t("按环境配置，后续部署生效", "Environment-specific values for subsequent deployments")
    )
    .task { await load() }.refreshable { await load() }
    .toolbar {
      WriteButton(api: controls.api, title: l.t("添加变量…", "Add variable…"), resume: true) {
        editor = PagesVariableItem(name: "", value: .null, creating: true)
      }.disabled(project == nil || busy || error != nil)
    }
    .sheet(item: $editor) { item in
      if let project {
        PagesVariableEditor(
          controls: controls, environment: environment, expected: project, item: item
        ) {
          await load()
        }
      }
    }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      let value = try await controls.read()
      _ = try PagesControls.variables(value, environment: .production)
      _ = try PagesControls.variables(value, environment: .preview)
      project = value
    } catch {
      self.error = error.localizedDescription
      project = nil
    }
  }
}

private struct PagesVariableEditor: View {
  let controls: PagesControls
  let environment: PagesEnvironment
  let expected: JSON
  let item: PagesVariableItem
  let changed: () async -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var value: String
  @State private var secret: Bool
  @State private var busy = false
  @State private var error: String?
  @State private var confirmSave = false
  @State private var confirmDelete = false
  init(
    controls: PagesControls, environment: PagesEnvironment, expected: JSON, item: PagesVariableItem,
    changed: @escaping () async -> Void
  ) {
    self.controls = controls
    self.environment = environment
    self.expected = expected
    self.item = item
    self.changed = changed
    _name = State(initialValue: item.name)
    let secret = item.value["type"].string == "secret_text"
    _secret = State(initialValue: secret)
    _value = State(initialValue: secret ? "" : item.value["value"].string)
  }
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: controls.api)
        Section(l.t("变量", "Variable")) {
          Text(l.t("变量名", "Variable name")).font(.caption).foregroundStyle(.secondary)
          TextField(l.t("变量名", "Variable name"), text: $name).textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(!item.creating)
          Toggle(l.t("作为密钥保存", "Store as secret"), isOn: $secret)
            .disabled(item.value["type"].string == "secret_text")
          if secret {
            SecureField(l.t("新密钥值", "New secret value"), text: $value)
          } else {
            Text(l.t("变量值", "Value")).font(.caption).foregroundStyle(.secondary)
            TextField(l.t("值", "Value"), text: $value, axis: .vertical).textInputAutocapitalization(
              .never
            ).autocorrectionDisabled()
          }
          LabeledContent(
            l.t("环境", "Environment"),
            value: environment == .production ? l.t("生产", "Production") : l.t("预览", "Preview"))
        }
        if let error { Section { Text(error).foregroundStyle(.red) } }
        Section {
          WriteButton(api: controls.api, title: l.t("保存…", "Save…"), icon: "checkmark") {
            confirmSave = true
          }.disabled(
            name.trimmed.isEmpty || (secret && value.isEmpty))
          if !item.creating {
            WriteButton(api: controls.api, title: l.t("删除变量…", "Delete variable…"), icon: "trash") {
              confirmDelete = true
            }
            .foregroundStyle(.red)
          }
        }
      }
      .disabled(busy)
      .navigationTitle(item.creating ? l.t("添加变量", "Add variable") : item.name)
      .toolbar { Button(l.t("关闭", "Close")) { dismiss() }.disabled(busy) }
      .confirmationDialog(
        l.t("保存变量", "Save variable"), isPresented: $confirmSave, titleVisibility: .visible
      ) {
        Button(l.t("保存", "Save")) { Task { await apply(removing: false) } }
      } message: {
        Text(l.t("将在所选环境保存，后续部署生效", "Saved to the selected environment for subsequent deployments"))
      }
      .confirmationDialog(
        l.t("删除变量", "Delete variable"), isPresented: $confirmDelete, titleVisibility: .visible
      ) {
        Button(l.t("删除", "Delete"), role: .destructive) { Task { await apply(removing: true) } }
      } message: {
        Text(item.name)
      }
    }
  }
  @MainActor private func apply(removing: Bool) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      _ = try await controls.saveVariable(
        environment: environment, name: name.trimmed,
        value: removing ? nil : value, secret: secret, expected: expected, creating: item.creating)
      value = ""
      await changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

struct PagesBuildSettings: View {
  let controls: PagesControls
  @Environment(\.locale) private var l
  @State private var snapshot: JSON?
  @State private var branch = ""
  @State private var command = ""
  @State private var output = ""
  @State private var root = ""
  @State private var caching = false
  @State private var deployBranch = ""
  @State private var busy = false
  @State private var error: String?
  @State private var status = ""
  @State private var pending: String?
  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      if busy { ProgressView() }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(l.t("刷新", "Refresh")) { Task { await load() } }
        }
      }
      if snapshot != nil {
        Section(l.t("构建设置", "Build settings")) {
          LabeledContent(l.t("生产分支", "Production branch")) {
            TextField(l.t("生产分支", "Production branch"), text: $branch).multilineTextAlignment(
              .trailing)
          }
          LabeledContent(l.t("构建命令", "Build command")) {
            TextField(l.t("构建命令", "Build command"), text: $command).multilineTextAlignment(
              .trailing)
          }
          LabeledContent(l.t("输出目录", "Output directory")) {
            TextField(l.t("输出目录", "Output directory"), text: $output).multilineTextAlignment(
              .trailing)
          }
          LabeledContent(l.t("根目录", "Root directory")) {
            TextField(l.t("根目录", "Root directory"), text: $root).multilineTextAlignment(.trailing)
          }
          Toggle(l.t("构建缓存", "Build caching"), isOn: $caching)
          WriteButton(api: controls.api, title: l.t("保存设置…", "Save settings…"), icon: "checkmark") {
            pending = "save"
          }
        }
        if ["github", "gitlab"].contains(snapshot?["source"]["type"].string ?? "") {
          Section(l.t("从 Git 部署", "Deploy from Git")) {
            LabeledContent(l.t("Git 分支", "Git branch")) {
              TextField(l.t("Git 分支", "Git branch"), text: $deployBranch).multilineTextAlignment(
                .trailing)
            }
            WriteButton(
              api: controls.api, title: l.t("部署分支…", "Deploy branch…"), icon: "arrow.up.doc"
            ) { pending = "deploy" }.disabled(
              deployBranch.trimmed.isEmpty)
          }
        }
        Section {
          WriteButton(api: controls.api, title: l.t("清除构建缓存…", "Purge build cache…"), icon: "trash")
          { pending = "purge" }
          .foregroundStyle(.red)
        }
      }
      if !status.isEmpty { Section { Text(status).foregroundStyle(.secondary) } }
    }
    .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(busy)
    .navigationTitle(l.t("构建与部署", "Build & deployment"))
    .task { await load() }.refreshable { await load() }
    .confirmationDialog(
      l.t("确认操作", "Confirm action"),
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      titleVisibility: .visible, presenting: pending
    ) { action in
      Button(
        action == "purge"
          ? l.t("清除缓存", "Purge cache")
          : action == "deploy" ? l.t("部署", "Deploy") : l.t("保存", "Save"),
        role: action == "purge" ? .destructive : nil
      ) {
        Task { await apply(action) }
      }
    } message: { action in
      Text(
        action == "deploy"
          ? l.t("将部署分支 ", "Deploy branch ") + deployBranch
            + l.t("，生产分支将更新线上服务", ". A production branch updates the live site")
          : action == "purge"
            ? l.t("下次构建将重新下载依赖", "The next build will download dependencies again")
            : l.t("构建设置将在后续部署生效", "Build settings apply to subsequent deployments"))
    }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      let value = try await controls.read()
      snapshot = value
      branch = value["production_branch"].string
      deployBranch = branch
      command = value["build_config"]["build_command"].string
      output = value["build_config"]["destination_dir"].string
      root = value["build_config"]["root_dir"].string
      caching = value["build_config"]["build_caching"] == .bool(true)
    } catch {
      self.error = error.localizedDescription
      snapshot = nil
    }
  }
  @MainActor private func apply(_ action: String) async {
    guard !busy, let snapshot else { return }
    busy = true
    defer { busy = false }
    error = nil
    status = ""
    pending = nil
    do {
      switch action {
      case "save":
        self.snapshot = try await controls.saveBuild(
          expected: snapshot, branch: branch, command: command, output: output, root: root,
          caching: caching)
        status = l.t("构建设置已保存", "Build settings saved")
      case "deploy":
        let deployment = try await controls.deploy(branch: deployBranch, expected: snapshot)
        status = l.t("已创建部署 ", "Deployment created ") + deployment["id"].string
      default:
        try await controls.purgeCache()
        status = l.t("清除缓存请求已受理", "Build cache purge request accepted")
      }
    } catch { self.error = error.localizedDescription }
  }
}

private struct PagesDeploymentLogs: View {
  let controls: PagesControls
  let deployment: JSON
  @Environment(\.locale) private var l
  @State private var live: JSON?
  @State private var logs: JSON?
  @State private var error: String?
  @State private var busy = false
  var body: some View {
    List {
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(l.t("重试", "Retry")) { Task { await load() } }
        }
      }
      if busy { ProgressView() }
      if let live {
        let stages = live["stages"].items
        ListMetricStrip(metrics: [
          (l.t("阶段", "Stages"), stages.count.formatted()),
          (
            l.t("已完成", "Succeeded"),
            stages.filter { $0["status"].string == "success" }.count.formatted()
          ),
          (
            l.t("失败", "Failed"),
            stages.filter { $0["status"].string == "failure" }.count.formatted()
          ),
        ])
        Section(l.t("阶段", "Stages")) {
          ForEach(Array(stages.enumerated()), id: \.offset) { _, stage in
            HStack {
              Text(stageName(stage["name"].string))
              Spacer(minLength: 8)
              ListStatus(
                text: stageStatus(stage["status"].string),
                color: stage["status"].string == "success"
                  ? .green : stage["status"].string == "failure" ? .red : .secondary)
            }
          }
          if let url = URL(string: live["url"].string), url.scheme == "https" {
            Link(l.t("打开部署", "Open deployment"), destination: url)
          }
        }
      }
      if let logs {
        Section(l.t("构建日志", "Build logs")) {
          if logs["data"].items.isEmpty {
            Text(l.t("暂无日志", "No logs available")).foregroundStyle(.secondary)
          }
          ForEach(Array(logs["data"].items.enumerated()), id: \.offset) { _, line in
            VStack(alignment: .leading, spacing: 3) {
              Text(line["line"].string).font(.caption.monospaced()).textSelection(.enabled)
              if !line["ts"].string.isEmpty {
                Text(listDate(line["ts"].string, locale: l)).font(.caption2.monospacedDigit())
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
      }
    }
    .navigationTitle(l.t("部署日志", "Deployment logs"))
    .navigationSubtitle(l.t("部署阶段与构建输出", "Deployment stages and build output"))
    .task { await load() }.refreshable { await load() }
    .toolbar {
      Button(l.t("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
        .disabled(busy)
    }
  }
  private func stageName(_ value: String) -> String {
    switch value {
    case "initialize": return l.t("初始化", "Initialize")
    case "clone_repo": return l.t("拉取代码", "Clone repository")
    case "build": return l.t("构建", "Build")
    case "deploy": return l.t("部署", "Deploy")
    case "queued": return l.t("排队", "Queued")
    default: return value
    }
  }
  private func stageStatus(_ value: String) -> String {
    switch value {
    case "success": return l.t("已完成", "Succeeded")
    case "failure": return l.t("失败", "Failed")
    case "active": return l.t("进行中", "In progress")
    case "idle": return l.t("等待中", "Waiting")
    case "canceled": return l.t("已取消", "Canceled")
    default: return value
    }
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      live = try await controls.api.json(
        "GET", controls.project + "/deployments/" + deployment["id"].string.segment)
      logs = try await controls.logs(deployment: deployment["id"].string)
    } catch { self.error = error.localizedDescription }
  }
}

private struct PagesFunctionsSettings: View {
  let controls: PagesControls
  @Environment(\.locale) private var l
  @State private var environment = PagesEnvironment.production
  @State private var snapshot: JSON?
  @State private var date = ""
  @State private var flags = ""
  @State private var busy = false
  @State private var error: String?
  @State private var confirm = false
  @State private var status = ""
  var body: some View {
    Form {
      ReadOnlyNotice(api: controls.api)
      Section {
        Picker(l.t("部署环境", "Deployment environment"), selection: $environment) {
          Text(l.t("生产", "Production")).tag(PagesEnvironment.production)
          Text(l.t("预览", "Preview")).tag(PagesEnvironment.preview)
        }.pickerStyle(.segmented)
      }
      if busy { ProgressView() }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(l.t("刷新", "Refresh")) { Task { await load() } }
        }
      }
      if snapshot != nil {
        Section(l.t("兼容性", "Compatibility")) {
          LabeledContent(l.t("兼容日期", "Compatibility date")) { TextField("YYYY-MM-DD", text: $date) }
          Text(l.t("兼容性标记", "Compatibility flags")).font(.caption).foregroundStyle(.secondary)
          TextField(
            l.t("兼容性标记，每行一个", "Compatibility flags, one per line"), text: $flags, axis: .vertical)
          WriteButton(api: controls.api, title: l.t("保存…", "Save…"), icon: "checkmark") {
            confirm = true
          }
        }
      }
      if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
    }
    .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(busy)
    .navigationTitle(l.t("Functions 兼容性", "Functions compatibility"))
    .task { await load() }.refreshable { await load() }
    .onChange(of: environment) { _, _ in populate() }
    .confirmationDialog(
      l.t("保存兼容性设置", "Save compatibility settings"), isPresented: $confirm,
      titleVisibility: .visible
    ) {
      Button(l.t("保存", "Save")) { Task { await save() } }
    } message: {
      Text(l.t("将固定兼容性日期，后续部署生效", "Pins the compatibility date for subsequent deployments"))
    }
  }
  private func populate() {
    date = snapshot?["deployment_configs"][environment.rawValue]["compatibility_date"].string ?? ""
    flags =
      snapshot?["deployment_configs"][environment.rawValue]["compatibility_flags"].items.map(
        \.string
      ).joined(separator: "\n") ?? ""
    status = ""
  }
  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      snapshot = try await controls.read()
      populate()
    } catch {
      self.error = error.localizedDescription
      snapshot = nil
    }
  }
  @MainActor private func save() async {
    guard !busy, let snapshot else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      self.snapshot = try await controls.saveFunctions(
        environment: environment, date: date.trimmed,
        flags: flags.split(whereSeparator: \.isNewline).map { String($0).trimmed },
        expected: snapshot)
      status = l.t("兼容性设置已保存", "Compatibility settings saved")
    } catch { self.error = error.localizedDescription }
  }
}
