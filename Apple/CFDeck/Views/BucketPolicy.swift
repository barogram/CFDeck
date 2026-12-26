import SwiftUI

struct BucketPolicy: View {
  let api: API
  let bucket: String
  let accountID: String
  @Environment(\.locale) private var locale
  @State private var kind = "cors"
  @State private var rules: [[String: Any]] = []
  @State private var snapshot = Data()
  @State private var loaded = false
  @State private var busy = false
  @State private var error: String?
  @State private var editor: BucketRuleEditor?
  @State private var removing: Int?
  @State private var requestID = UUID()
  @State private var saving = false
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  private var path: String {
    "/accounts/\(accountID)/r2/buckets/\(bucket.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? "")/\(kind)"
  }
  private var addRule: some View {
    let title =
      kind == "cors"
      ? text("添加 CORS 规则…", "Add CORS rule…")
      : text("添加生命周期规则…", "Add lifecycle rule…")
    return WriteButton(api: api, title: title, resume: true) {
      guard loaded && !busy else { return }
      editor = BucketRuleEditor(index: nil, rule: [:])
    }.disabled(!loaded || busy)
  }
  var body: some View {
    List {
      Section {
        Picker(text("策略", "Policy"), selection: $kind) {
          Text("CORS").tag("cors")
          Text(text("生命周期", "Lifecycle")).tag("lifecycle")
        }.pickerStyle(.segmented).disabled(saving)
      }
      ReadOnlyNotice(api: api)
      if loaded {
        ListMetricStrip(metrics: policyMetrics)
      }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(text("重试", "Retry")) { Task { await load() } }
        }
      }
      if kind == "lifecycle" {
        Text(
          text(
            "生命周期策略会自动删除对象或调整存储类型。保存前请核对前缀和时间条件",
            "Lifecycle policies can automatically delete objects or change storage class. Review the prefix and timing before saving"
          )
        ).font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
        Section {
          HStack(alignment: .firstTextBaseline) {
            Text(rule["id"] as? String ?? text("规则", "Rule") + " \(index+1)").font(.headline)
            Spacer(minLength: 8)
            if kind == "lifecycle" {
              let enabled = rule["enabled"] as? Bool == true
              ListStatus(
                text: enabled ? text("已启用", "Enabled") : text("已停用", "Disabled"),
                color: enabled ? .green : .secondary)
            }
          }
          if kind == "cors" {
            let allowed = rule["allowed"] as? [String: Any] ?? [:]
            LabeledContent(
              text("来源", "Origins"),
              value: (allowed["origins"] as? [String] ?? []).joined(separator: ", "))
            LabeledContent(
              text("方法", "Methods"),
              value: (allowed["methods"] as? [String] ?? []).joined(separator: ", "))
          } else {
            let prefix = (rule["conditions"] as? [String: Any])?["prefix"] as? String ?? ""
            LabeledContent(
              text("前缀", "Prefix"),
              value: prefix.isEmpty ? text("整个桶", "Entire bucket") : prefix)
            if rule["deleteObjectsTransition"] != nil {
              Label(text("包含自动删除", "Includes automatic deletion"), systemImage: "trash")
                .foregroundStyle(.orange)
            }
          }
          HStack {
            WriteButton(api: api, title: text("编辑…", "Edit…"), icon: "pencil", resume: true) {
              editor = BucketRuleEditor(index: index, rule: rule)
            }
            Spacer()
            WriteButton(api: api, title: text("删除…", "Delete…"), icon: "trash") { removing = index }
          }.buttonStyle(.borderless).disabled(busy || !loaded)
        }
      }
      if loaded && rules.isEmpty {
        EmptyResource(
          title: text("未设置规则", "No rules configured"), systemImage: "list.bullet.rectangle"
        ) {
          addRule.accessibilityIdentifier("addEmptyRule")
        }
      }
    }.navigationTitle(bucket)
      .navigationSubtitle(
        kind == "cors"
          ? text("跨域来源与允许的方法", "Cross-origin sources and allowed methods")
          : text("对象保留、自动删除与存储转换", "Retention, automatic deletion and storage transitions")
      )
      .toolbar {
        Button(text("刷新", "Refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
          .disabled(busy)
        addRule.accessibilityIdentifier("addBucketRule")
      }
      .overlay { if busy { ProgressView() } }
      .refreshable { await load() }
      .onChange(of: kind) { _, _ in
        rules = []
        loaded = false
        removing = nil
        editor = nil
      }
      .task(id: kind) { await load() }
      .sheet(item: $editor) { item in
        BucketRuleForm(
          api: api, bucket: bucket, path: path, kind: kind, rule: item.rule, originalRules: rules,
          expected: snapshot, index: item.index, english: locale.identifier.hasPrefix("en")
        ) { await load() }
      }
      .confirmationDialog(
        text("删除规则", "Delete rule"),
        isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
        titleVisibility: .visible
      ) {
        Button(text("删除", "Delete"), role: .destructive) {
          if let index = removing {
            removing = nil
            Task { await remove(index) }
          }
        }
      } message: {
        Text(text("将保留其他规则", "Other rules will be preserved"))
      }
  }
  private var policyMetrics: [(String, String)] {
    if kind == "lifecycle" {
      return [
        (text("规则", "Rules"), rules.count.formatted()),
        (text("已启用", "Enabled"), rules.filter { $0["enabled"] as? Bool == true }.count.formatted()),
        (
          text("自动删除", "Auto-delete"),
          rules.filter { $0["deleteObjectsTransition"] != nil }.count.formatted()
        ),
      ]
    }
    let allowed = rules.compactMap { $0["allowed"] as? [String: Any] }
    return [
      (text("规则", "Rules"), rules.count.formatted()),
      (
        text("来源", "Origins"),
        Set(allowed.flatMap { $0["origins"] as? [String] ?? [] }).count.formatted()
      ),
      (
        text("方法", "Methods"),
        Set(allowed.flatMap { $0["methods"] as? [String] ?? [] }).count.formatted()
      ),
    ]
  }
  @MainActor private func load() async {
    guard !saving else { return }
    let current = kind
    let id = UUID()
    requestID = id
    busy = true
    defer { if requestID == id { busy = false } }
    error = nil
    do {
      let value = try await bucketRules(api, path)
      guard requestID == id, kind == current, !Task.isCancelled else { return }
      snapshot = try bucketFingerprint(value)
      rules = value
      loaded = true
    } catch {
      guard requestID == id, kind == current, !Task.isCancelled else { return }
      self.error = error.localizedDescription
      rules = []
      loaded = false
    }
  }
  @MainActor private func remove(_ index: Int) async {
    guard api.allowWrites, loaded, !busy, rules.indices.contains(index) else { return }
    saving = true
    busy = true
    do {
      var next = rules
      next.remove(at: index)
      try await bucketSave(
        api, path, kind: kind, expected: snapshot, next: next,
        english: locale.identifier.hasPrefix("en"))
      saving = false
      busy = false
      await load()
    } catch {
      saving = false
      busy = false
      self.error = error.localizedDescription
    }
  }
}
private struct BucketRuleEditor: Identifiable {
  let id = UUID()
  let index: Int?
  let rule: [String: Any]
}
private struct BucketRuleForm: View {
  let api: API
  let bucket: String
  let path: String
  let kind: String
  let rule: [String: Any]
  let originalRules: [[String: Any]]
  let expected: Data
  let index: Int?
  let english: Bool
  let refresh: () async -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var id = ""
  @State private var origins = ""
  @State private var methods: Set<String> = ["GET", "HEAD"]
  @State private var headers = ""
  @State private var exposed = ""
  @State private var maxAge = ""
  @State private var prefix = ""
  @State private var enabled = true
  @State private var deleteAfter = ""
  @State private var abortAfter = ""
  @State private var archiveAfter = ""
  @State private var deletionMode = "Age"
  @State private var deleteDate = Date()
  @State private var loadedDate = false
  @State private var reviewing = false
  @State private var proposed: [[String: Any]] = []
  private var autoDelete: Bool {
    kind == "lifecycle" && enabled
      && (deletionMode == "Date" || (deletionMode == "Age" && !deleteAfter.isEmpty))
  }
  private var summary: String {
    if kind == "cors" {
      return [bucket, origins, methods.sorted().joined(separator: ", ")].joined(separator: "\n")
    }
    let scope = prefix.isEmpty ? text("整个存储桶", "Entire bucket") : prefix
    let removal =
      autoDelete
      ? text(
        "\n匹配的已有和未来对象将按规则自动删除。",
        "\nExisting and future matching objects will be deleted on schedule.") : ""
    return bucket + " · " + id + "\n" + scope + removal
  }
  @State private var busy = false
  @State private var error: String?
  private func text(_ zh: String, _ en: String) -> String { english ? en : zh }
  var body: some View {
    NavigationStack {
      Form {
        TextField(text("规则名称", "Rule ID"), text: $id).textInputAutocapitalization(.never)
          .accessibilityIdentifier("policyName")
        if kind == "cors" {
          TextField(
            text("允许来源，每行一个", "Allowed origins, one per line"), text: $origins, axis: .vertical
          ).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier(
            "policyOrigins")
          Section(text("允许方法", "Allowed methods")) {
            ForEach(["GET", "HEAD", "PUT", "POST", "DELETE"], id: \.self) { method in
              Toggle(
                method,
                isOn: Binding(
                  get: { methods.contains(method) },
                  set: { if $0 { methods.insert(method) } else { methods.remove(method) } }))
            }
          }
          TextField(
            text("允许请求头，每行一个", "Allowed headers, one per line"), text: $headers, axis: .vertical
          ).textInputAutocapitalization(.never)
          TextField(
            text("暴露响应头，每行一个", "Exposed headers, one per line"), text: $exposed, axis: .vertical
          ).textInputAutocapitalization(.never)
          TextField(text("缓存秒数（选填）", "Max age in seconds (optional)"), text: $maxAge).keyboardType(
            .numberPad)
          Text(text("来源规则不会使私有对象公开", "CORS does not make private objects public")).font(.caption)
            .foregroundStyle(.secondary)
        } else {
          Toggle(text("启用", "Enabled"), isOn: $enabled)
          TextField(
            text("对象前缀（留空匹配整个桶）", "Object prefix (empty matches entire bucket)"), text: $prefix
          ).textInputAutocapitalization(.never)
          Section(text("删除对象", "Delete objects")) {
            Picker(text("条件", "Condition"), selection: $deletionMode) {
              Text(text("对象年龄", "Object age")).tag("Age")
              Text(text("指定日期", "On date")).tag("Date")
              Text(text("不自动删除", "Keep objects")).tag("None")
            }
            if deletionMode == "Age" {
              TextField(
                text("对象年龄天数（留空不设置）", "Object age in days (empty to omit)"), text: $deleteAfter
              ).keyboardType(.decimalPad)
            }
            if deletionMode == "Date" {
              DatePicker(text("删除时间", "Delete after"), selection: $deleteDate)
            }
          }
          TextField(
            text("未完成分片保留天数（选填）", "Abort multipart after days (optional)"), text: $abortAfter
          ).keyboardType(.decimalPad)
          TextField(
            text("转低频存储天数（选填）", "Infrequent Access after days (optional)"), text: $archiveAfter
          ).keyboardType(.decimalPad)
          Text(
            text(
              "留空会移除对应的原有条件。删除动作会影响匹配前缀的已有和未来对象",
              "Empty values remove the corresponding condition. Deletion affects existing and future objects matching the prefix"
            )
          ).font(.caption).foregroundStyle(.orange)
        }
      }
      .disabled(busy)
      .scrollDismissesKeyboard(.immediately)
      .navigationTitle(kind == "cors" ? "CORS" : text("生命周期规则", "Lifecycle rule"))
      .alert(text("保存规则？", "Save rule?"), isPresented: $reviewing) {
        Button(text("取消", "Cancel"), role: .cancel) {}
        Button(text("确认保存", "Confirm save"), role: autoDelete ? .destructive : nil) {
          Task { await save() }
        }
      } message: {
        Text(summary)
      }
      .alert(
        text("未能保存规则", "Could not save rule"),
        isPresented: Binding(
          get: { error != nil }, set: { if !$0 { error = nil } }
        )
      ) {
        Button(text("好", "OK")) { error = nil }
      } message: {
        Text(error ?? "")
      }
      .interactiveDismissDisabled(busy)
      .task { populate() }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(text("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(text("保存", "Save")) { review() }
            .disabled(busy || !api.allowWrites).accessibilityIdentifier("savePolicy")
        }
      }
    }
  }
  private func lines(_ value: String) -> [String] {
    Array(
      Set(
        value.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
          .filter { !$0.isEmpty })
    ).sorted()
  }
  private func age(_ item: Any?) -> String {
    guard let condition = (item as? [String: Any])?["condition"] as? [String: Any],
      let seconds = condition["maxAge"] as? Double
    else { return "" }
    return String(seconds / 86400)
  }
  private func populate() {
    id = rule["id"] as? String ?? ""
    if kind == "cors" {
      let allowed = rule["allowed"] as? [String: Any] ?? [:]
      origins = (allowed["origins"] as? [String] ?? []).joined(separator: "\n")
      methods = Set(allowed["methods"] as? [String] ?? ["GET", "HEAD"])
      headers = (allowed["headers"] as? [String] ?? []).joined(separator: "\n")
      exposed = (rule["exposeHeaders"] as? [String] ?? []).joined(separator: "\n")
      maxAge = (rule["maxAgeSeconds"] as? Int).map(String.init) ?? ""
    } else {
      prefix = (rule["conditions"] as? [String: Any])?["prefix"] as? String ?? ""
      enabled = rule["enabled"] as? Bool ?? true
      deleteAfter = age(rule["deleteObjectsTransition"])
      abortAfter = age(rule["abortMultipartUploadsTransition"])
      archiveAfter = age((rule["storageClassTransitions"] as? [[String: Any]])?.first)
      let condition =
        (rule["deleteObjectsTransition"] as? [String: Any])?["condition"] as? [String: Any]
      let fractional = ISO8601DateFormatter()
      fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      if let date = condition?["date"] as? String,
        let value = ISO8601DateFormatter().date(from: date) ?? fractional.date(from: date)
      {
        loadedDate = true
        deletionMode = "Date"
        deleteDate = value
      } else {
        deletionMode = deleteAfter.isEmpty ? "None" : "Age"
      }
    }
  }
  private func invalid(_ message: String) -> NSError {
    NSError(domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }
  private func ageCondition(_ value: String) throws -> [String: Any]? {
    if value.isEmpty { return nil }
    guard let days = Double(value), days.isFinite, days > 0, days <= 36500 else {
      throw invalid(
        text("天数需为 0 至 36500 之间的正数", "Days must be greater than zero and at most 36500"))
    }
    let seconds = Int((days * 86400).rounded())
    guard seconds > 0 else { throw invalid(text("时间不能少于一秒", "Enter at least one second")) }
    return ["condition": ["type": "Age", "maxAge": seconds]]
  }
  private func review() {
    do {
      var nextRule = rule
      let identifier = id.trimmingCharacters(in: .whitespacesAndNewlines)
      if !identifier.isEmpty {
        guard identifier.utf8.count <= 255,
          !originalRules.enumerated().contains(where: {
            $0.offset != index && $0.element["id"] as? String == identifier
          })
        else { throw invalid(text("规则名称重复或过长", "Rule ID is duplicated or too long")) }
        nextRule["id"] = identifier
      } else if kind == "lifecycle" {
        throw invalid(text("请填写规则名称", "Enter a rule ID"))
      } else {
        nextRule.removeValue(forKey: "id")
      }
      if kind == "cors" {
        let originValues = lines(origins)
        guard !originValues.isEmpty, !methods.isEmpty,
          originValues.allSatisfy({ value in
            if value == "*" { return true }
            guard
              let url = URLComponents(
                string: value.replacingOccurrences(of: "*", with: "wildcard")),
              ["http", "https"].contains(url.scheme), url.host != nil, url.user == nil,
              url.password == nil, url.path.isEmpty, url.query == nil, url.fragment == nil
            else { return false }
            return true
          })
        else { throw invalid(text("请填写有效来源和允许方法", "Enter valid origins and allowed methods")) }
        nextRule["allowed"] = [
          "origins": originValues, "methods": methods.sorted(), "headers": lines(headers),
        ]
        nextRule["exposeHeaders"] = lines(exposed)
        if maxAge.isEmpty {
          nextRule.removeValue(forKey: "maxAgeSeconds")
        } else {
          guard let seconds = Int(maxAge), seconds >= 0, seconds <= 86400 else {
            throw invalid(text("缓存秒数需为 0 至 86400", "Max age must be 0 to 86400 seconds"))
          }
          nextRule["maxAgeSeconds"] = seconds
        }
      } else {
        if let deletion = rule["deleteObjectsTransition"], age(deletion).isEmpty,
          !loadedDate
        {
          throw invalid(
            text(
              "无法识别原有删除条件，请在 Cloudflare 核对",
              "Review the unsupported deletion condition in Cloudflare."))
        }
        if let abort = rule["abortMultipartUploadsTransition"], age(abort).isEmpty {
          throw invalid(
            text("无法识别分片保留条件，请在 Cloudflare 核对", "Review the multipart condition in Cloudflare."))
        }
        if let transitions = rule["storageClassTransitions"] as? [[String: Any]],
          transitions.count > 1 || transitions.contains(where: { age($0).isEmpty })
        {
          throw invalid(
            text(
              "此规则包含其他存储转换条件，请在 Cloudflare 编辑",
              "Edit this advanced storage transition in Cloudflare."))
        }
        nextRule["enabled"] = enabled
        var conditions = rule["conditions"] as? [String: Any] ?? [:]
        conditions["prefix"] = prefix
        nextRule["conditions"] = conditions
        if deletionMode == "Date" {
          nextRule["deleteObjectsTransition"] = [
            "condition": ["type": "Date", "date": ISO8601DateFormatter().string(from: deleteDate)]
          ]
        } else if deletionMode == "Age" {
          nextRule["deleteObjectsTransition"] = try ageCondition(deleteAfter)
        } else {
          nextRule.removeValue(forKey: "deleteObjectsTransition")
        }
        nextRule["abortMultipartUploadsTransition"] = try ageCondition(abortAfter)
        if var transition = try ageCondition(archiveAfter) {
          transition["storageClass"] = "InfrequentAccess"
          nextRule["storageClassTransitions"] = [transition]
        } else if let transitions = rule["storageClassTransitions"] as? [[String: Any]],
          transitions.count == 1, !age(transitions.first).isEmpty
        {
          nextRule.removeValue(forKey: "storageClassTransitions")
        }
        guard
          nextRule["deleteObjectsTransition"] != nil
            || nextRule["abortMultipartUploadsTransition"] != nil
            || (nextRule["storageClassTransitions"] as? [[String: Any]])?.isEmpty == false
        else {
          throw invalid(text("请至少设置一个生命周期动作", "Choose at least one lifecycle action"))
        }
      }
      var next = originalRules
      if let index { next[index] = nextRule } else { next.append(nextRule) }
      proposed = next
      reviewing = true
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func save() async {
    guard !busy, api.allowWrites, !proposed.isEmpty else { return }
    busy = true
    defer { busy = false }
    do {
      try await bucketSave(
        api, path, kind: kind, expected: expected, next: proposed, english: english)
      await refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
