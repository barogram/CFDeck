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
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  private var path: String {
    "/accounts/\(accountID)/r2/buckets/\(bucket.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? "")/\(kind)"
  }
  var body: some View {
    List {
      Section {
        Picker(text("策略", "Policy"), selection: $kind) {
          Text("CORS").tag("cors")
          Text(text("生命周期", "Lifecycle")).tag("lifecycle")
        }.pickerStyle(.segmented)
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
          Text(rule["id"] as? String ?? text("规则", "Rule") + " \(index+1)").font(.headline)
          if kind == "cors" {
            let allowed = rule["allowed"] as? [String: Any] ?? [:]
            LabeledContent(
              text("来源", "Origins"),
              value: (allowed["origins"] as? [String] ?? []).joined(separator: ", "))
            LabeledContent(
              text("方法", "Methods"),
              value: (allowed["methods"] as? [String] ?? []).joined(separator: ", "))
          } else {
            LabeledContent(
              text("前缀", "Prefix"),
              value: (rule["conditions"] as? [String: Any])?["prefix"] as? String
                ?? text("整个桶", "Entire bucket"))
            LabeledContent(
              text("状态", "Status"),
              value: rule["enabled"] as? Bool == true
                ? text("已启用", "Enabled") : text("已停用", "Disabled"))
            if rule["deleteObjectsTransition"] != nil {
              Label(text("包含自动删除", "Includes automatic deletion"), systemImage: "trash")
                .foregroundStyle(.orange)
            }
          }
          if api.allowWrites {
            HStack {
              Button(text("编辑…", "Edit…")) { editor = BucketRuleEditor(index: index, rule: rule) }
                .buttonStyle(.borderless)
              Button(text("删除…", "Delete…"), role: .destructive) { removing = index }.buttonStyle(
                .borderless)
            }.disabled(busy)
          }
        }
      }
      if loaded && rules.isEmpty {
        ContentUnavailableView(
          text("未设置规则", "No rules configured"), systemImage: "list.bullet.rectangle")
      }
      if api.allowWrites && loaded {
        Button(text("添加规则…", "Add rule…"), systemImage: "plus") {
          editor = BucketRuleEditor(index: nil, rule: [:])
        }.disabled(busy)
      }
    }.navigationTitle(bucket)
      .overlay { if busy { ProgressView() } }
      .task { await load() }.refreshable { await load() }.onChange(of: kind) { _, _ in
        loaded = false
        Task { await load() }
      }
      .sheet(item: $editor) { item in
        BucketRuleForm(
          api: api, path: path, kind: kind, rule: item.rule, originalRules: rules,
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
  @MainActor private func load() async {
    busy = true
    defer { busy = false }
    error = nil
    do {
      let value = try await bucketRules(api, path)
      rules = value
      snapshot = try bucketFingerprint(value)
      loaded = true
    } catch {
      self.error = error.localizedDescription
      loaded = false
    }
  }
  @MainActor private func remove(_ index: Int) async {
    guard api.allowWrites, !busy, rules.indices.contains(index) else { return }
    busy = true
    do {
      var next = rules
      next.remove(at: index)
      try await bucketSave(
        api, path, kind: kind, expected: snapshot, next: next,
        english: locale.identifier.hasPrefix("en"))
      busy = false
      await load()
    } catch {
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
private func bucketFingerprint(_ rules: [[String: Any]]) throws -> Data {
  try JSONSerialization.data(withJSONObject: rules, options: .sortedKeys)
}
private func bucketRules(_ api: API, _ path: String) async throws -> [[String: Any]] {
  let data: Data
  do { data = try await api.request("GET", path) } catch let issue as DeckError
    where issue.status == 404 && path.hasSuffix("/cors")
  {
    _ = try await api.request("GET", String(path.dropLast(5)))
    return []
  }
  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
  guard let result = json?["result"] as? [String: Any] ?? json else {
    throw NSError(domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法读取存储桶策略"])
  }
  if result.isEmpty { return [] }
  guard let rules = result["rules"] as? [[String: Any]] else {
    throw NSError(domain: "CFDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "存储桶策略格式不受支持"])
  }
  return rules
}
private func bucketSave(
  _ api: API, _ path: String, kind: String, expected: Data, next: [[String: Any]], english: Bool
) async throws {
  guard api.allowWrites else {
    throw NSError(
      domain: "CFDeck", code: 403,
      userInfo: [
        NSLocalizedDescriptionKey: english ? "Enable changes in account settings" : "请先在账户设置中允许修改"
      ])
  }
  let current = try await bucketRules(api, path)
  guard try bucketFingerprint(current) == expected else {
    throw NSError(
      domain: "CFDeck", code: 409,
      userInfo: [
        NSLocalizedDescriptionKey: english
          ? "Policy changed. Refresh and review again." : "策略已发生变化，请刷新后重新核对"
      ])
  }
  if kind == "cors" && next.isEmpty {
    _ = try await api.request("DELETE", path)
  } else {
    _ = try await api.request(
      "PUT", path, body: try JSONSerialization.data(withJSONObject: ["rules": next]))
  }
  let observed = try await bucketRules(api, path)
  guard try bucketFingerprint(observed) == bucketFingerprint(next) else {
    throw NSError(
      domain: "CFDeck", code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: english
          ? "Change not confirmed. Refresh before retrying." : "尚未确认修改成功，请刷新后再决定是否重试"
      ])
  }
}
private struct BucketRuleForm: View {
  let api: API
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
  @State private var confirmed = false
  @State private var busy = false
  @State private var error: String?
  private func text(_ zh: String, _ en: String) -> String { english ? en : zh }
  var body: some View {
    NavigationStack {
      Form {
        TextField(text("规则名称", "Rule ID"), text: $id).textInputAutocapitalization(.never)
        if kind == "cors" {
          TextField(
            text("允许来源，每行一个", "Allowed origins, one per line"), text: $origins, axis: .vertical
          ).textInputAutocapitalization(.never).autocorrectionDisabled()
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
        Toggle(text("已核对并确认保存", "Reviewed and confirm change"), isOn: $confirmed)
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle(kind == "cors" ? "CORS" : text("生命周期规则", "Lifecycle rule"))
        .task { populate() }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(text("取消", "Cancel")) { dismiss() }.disabled(busy)
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(text("保存", "Save")) { Task { await save() } }.disabled(
              busy || !confirmed || !api.allowWrites)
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
      if let date = condition?["date"] as? String,
        let value = ISO8601DateFormatter().date(from: date)
      {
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
    return ["condition": ["type": "Age", "maxAge": Int(days * 86400)]]
  }
  @MainActor private func save() async {
    busy = true
    defer { busy = false }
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
        nextRule["enabled"] = enabled
        nextRule["conditions"] = ["prefix": prefix]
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
        } else {
          nextRule.removeValue(forKey: "storageClassTransitions")
        }
      }
      var next = originalRules
      if let index { next[index] = nextRule } else { next.append(nextRule) }
      try await bucketSave(api, path, kind: kind, expected: expected, next: next, english: english)
      await refresh()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
