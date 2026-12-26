import SwiftUI

private struct PagesBindingSelection: Identifiable {
  let id = UUID()
  let kind: PagesBindingKind
  let name: String?
  let value: JSON
  let expected: JSON
  let environment: PagesEnvironment
}

struct PagesBindings: View {
  let controls: PagesControls
  @Environment(\.locale) private var l
  @State private var environment = PagesEnvironment.production
  @State private var project: JSON?
  @State private var busy = false
  @State private var error: String?
  @State private var selected: PagesBindingSelection?
  private var english: Bool { l.language.languageCode?.identifier == "en" }
  private var count: Int {
    guard let project else { return 0 }
    return PagesBindingKind.allCases.reduce(0) {
      $0 + ((try? $1.entries(in: project, environment: environment).count) ?? 0)
    }
  }

  var body: some View {
    List {
      ReadOnlyNotice(api: controls.api)
      Section {
        Picker(l.t("部署环境", "Deployment environment"), selection: $environment) {
          Text(l.t("生产", "Production")).tag(PagesEnvironment.production)
          Text(l.t("预览", "Preview")).tag(PagesEnvironment.preview)
        }.pickerStyle(.segmented).disabled(busy)
      } footer: {
        Text(
          l.t(
            "绑定供下次部署的 Pages Functions 使用",
            "Bindings are used by Pages Functions on the next deployment."))
      }
      if let error {
        Text(error).foregroundStyle(.red)
        Button(l.t("重试", "Retry")) { Task { await load() } }
      }
      if busy { ProgressView() }
      if let project, error == nil {
        ListMetricStrip(metrics: [
          (l.t("绑定", "Bindings"), count.formatted()),
          (
            l.t("资源类型", "Resource types"),
            PagesBindingKind.allCases.filter {
              ((try? $0.entries(in: project, environment: environment).count) ?? 0) > 0
            }.count.formatted()
          ),
        ])
        ForEach(PagesBindingKind.allCases) { kind in
          let entries = (try? kind.entries(in: project, environment: environment)) ?? [:]
          if !entries.isEmpty {
            Section(kind.title(english: english)) {
              ForEach(entries.keys.sorted(), id: \.self) { name in
                Button {
                  selected = PagesBindingSelection(
                    kind: kind, name: name, value: entries[name] ?? [:], expected: project,
                    environment: environment)
                } label: {
                  HStack {
                    VStack(alignment: .leading, spacing: 4) {
                      Text(name).font(.body.monospaced()).foregroundStyle(.primary)
                      if let target = kind.fields.lazy.map({ entries[name]?[$0.key].string ?? "" })
                        .first(where: { !$0.isEmpty })
                      {
                        Text(target).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                      }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                  }
                }.buttonStyle(.plain)
              }
            }
          }
        }
        if count == 0 {
          EmptyResource(title: l.t("未配置资源绑定", "No resource bindings"), systemImage: "link") {
            addButton
          }
        }
      }
    }
    .navigationTitle(l.t("Functions 资源绑定", "Functions resource bindings"))
    .navigationSubtitle(l.t("按生产与预览环境管理资源", "Resources for production and preview"))
    .task { await load() }.refreshable { await load() }
    .toolbar { addButton }
    .sheet(item: $selected) { item in
      PagesBindingEditor(controls: controls, item: item) { await load() }
    }
  }

  private var addButton: some View {
    WriteButton(api: controls.api, title: l.t("添加绑定…", "Add binding…"), resume: true) {
      if let project {
        selected = PagesBindingSelection(
          kind: .kv, name: nil, value: [:], expected: project, environment: environment)
      }
    }.disabled(project == nil || busy || error != nil)
  }

  @MainActor private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    do {
      let result = try await controls.read()
      for environment in PagesEnvironment.allCases {
        for kind in PagesBindingKind.allCases {
          _ = try kind.entries(in: result, environment: environment)
        }
      }
      project = result
    } catch {
      project = nil
      self.error = error.localizedDescription
    }
  }
}

private struct PagesBindingEditor: View {
  let controls: PagesControls
  let item: PagesBindingSelection
  let changed: () async -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var kind: PagesBindingKind
  @State private var name: String
  @State private var values: [String: String]
  @State private var busy = false
  @State private var error: String?
  @State private var reviewing = false
  @State private var deleting = false
  private var english: Bool { l.language.languageCode?.identifier == "en" }
  private var environmentName: String {
    item.environment == .production ? l.t("生产", "Production") : l.t("预览", "Preview")
  }
  private var reviewSummary: String {
    let resource = kind.title(english: english)
    var lines = ["\(environmentName) · \(resource)", name]
    for field in kind.fields {
      guard let value = values[field.key], !value.isEmpty else { continue }
      let label = english ? field.en : field.zh
      lines.append("\(label) · \(value)")
    }
    return lines.joined(separator: "\n")
  }

  init(controls: PagesControls, item: PagesBindingSelection, changed: @escaping () async -> Void) {
    self.controls = controls
    self.item = item
    self.changed = changed
    _kind = State(initialValue: item.kind)
    _name = State(initialValue: item.name ?? "")
    var fields = item.value.fields.mapValues(\.string)
    if item.kind == .service && fields["environment"]?.isEmpty != false {
      fields["environment"] = "production"
    }
    _values = State(initialValue: fields)
  }

  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: controls.api)
        Section {
          LabeledContent(l.t("部署环境", "Deployment environment"), value: environmentName)
          Picker(l.t("资源类型", "Resource type"), selection: $kind) {
            ForEach(PagesBindingKind.allCases) { Text($0.title(english: english)).tag($0) }
          }.disabled(item.name != nil)
          LabeledContent(l.t("绑定名称", "Binding name")) {
            TextField("MY_RESOURCE", text: $name).multilineTextAlignment(.trailing)
              .accessibilityIdentifier("pagesBindingName")
          }
        }
        if !kind.fields.isEmpty {
          Section(kind.title(english: english)) {
            ForEach(kind.fields, id: \.key) { field in
              LabeledContent(english ? field.en : field.zh) {
                TextField(
                  english ? field.en : field.zh,
                  text: Binding(get: { values[field.key] ?? "" }, set: { values[field.key] = $0 })
                )
                .multilineTextAlignment(.trailing).accessibilityIdentifier(
                  "pagesBinding-" + field.key)
              }
            }
          }
        }
        if let error { Text(error).foregroundStyle(.red) }
        if item.name != nil {
          Section {
            WriteButton(api: controls.api, title: l.t("删除绑定…", "Delete binding…"), icon: "trash") {
              deleting = true
            }.foregroundStyle(.red)
          }
        }
      }
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .navigationTitle(item.name == nil ? l.t("添加绑定", "Add binding") : l.t("编辑绑定", "Edit binding"))
      .disabled(busy).overlay { if busy { ProgressView() } }
      .onChange(of: kind) { _, new in
        guard item.name == nil else { return }
        values = new == .service ? ["environment": "production"] : [:]
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(l.t("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          WriteButton(api: controls.api, title: l.t("保存", "Save"), icon: "checkmark") {
            do {
              _ = try kind.entry(values: values)
              guard name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil
              else {
                throw DeckError("请填写有效绑定名称", "Enter a valid binding name.")
              }
              error = nil
              reviewing = true
            } catch { self.error = error.localizedDescription }
          }.disabled(busy).accessibilityIdentifier("savePagesBinding")
        }
      }
      .alert(l.t("保存资源绑定？", "Save resource binding?"), isPresented: $reviewing) {
        Button(l.t("取消", "Cancel"), role: .cancel) {}
        Button(l.t("确认保存", "Confirm save")) { Task { await save(removing: false) } }
      } message: {
        Text(reviewSummary)
      }
      .alert(l.t("删除资源绑定？", "Delete resource binding?"), isPresented: $deleting) {
        Button(l.t("取消", "Cancel"), role: .cancel) {}
        Button(l.t("删除绑定", "Delete binding"), role: .destructive) {
          Task { await save(removing: true) }
        }
      } message: {
        Text(
          environmentName + " · " + (item.name ?? "") + "\n"
            + l.t("不删除 Cloudflare 中的原始资源", "The original Cloudflare resource is kept."))
      }
    }.interactiveDismissDisabled(busy)
  }

  @MainActor private func save(removing: Bool) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let value = removing ? nil : try kind.entry(values: values)
      _ = try await controls.saveBinding(
        kind: kind, environment: item.environment, originalName: item.name,
        name: removing ? (item.name ?? name) : name, value: value, expected: item.expected)
      await changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
