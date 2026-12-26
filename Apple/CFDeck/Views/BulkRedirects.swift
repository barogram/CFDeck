import SwiftUI

struct BulkRedirects: View {
  let api: API
  let accountID: String
  @Environment(\.locale) private var locale
  @State private var rules: [[String: Any]]?
  @State private var lists: [TNItem] = []
  @State private var name = ""
  @State private var description = ""
  @State private var adding = false
  @State private var loaded = false
  @State private var busy = false
  @State private var error: String?
  private var base: String { "/accounts/\(accountID)/rules/lists" }
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange) }
      ForEach(lists) { list in
        HStack {
          NavigationLink {
            BRDetail(api: api, accountID: accountID, list: list)
          } label: {
            let state = ruleState(list)
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 18) {
                listName(list).frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
                itemCount(list).frame(width: 132, alignment: .leading)
                modified(list).frame(width: 200, alignment: .leading)
                ListStatus(text: state.0, color: state.1).frame(width: 112, alignment: .leading)
              }
              VStack(alignment: .leading, spacing: 6) {
                listName(list)
                HStack { itemCount(list); ListStatus(text: state.0, color: state.1) }
                modified(list)
              }
            }.padding(.vertical, 4)
          }
          if api.allowWrites {
            ConfirmRowDeletion(name: list.name, resource: t("重定向列表", "Redirect list")) { typed in
              let path = base + "/" + list.id.segment
              let latest = try TNJSON.result(await api.request("GET", path))
              guard latest["id"] as? String == list.id, latest["name"] as? String == typed,
                latest["kind"] as? String == "redirect",
                latest["modified_on"] as? String == list.value["modified_on"] as? String
              else { throw DeckError.conflict }
              try await BRDetail.deleteList(api: api, accountID: accountID, list: list, locale: locale)
              await load()
            }.disabled(busy)
          }
        }
      }
      if busy { ProgressView() }
      if loaded && !busy && lists.isEmpty && error == nil {
        EmptyResource(title: t("没有重定向列表", "No redirect lists"), systemImage: "arrow.turn.up.right")
        {
          WriteButton(api: api, title: t("添加列表…", "Add list…"), resume: true) { adding = true }
        }
      }
    }.navigationTitle(t("批量重定向", "Bulk Redirects"))
      .navigationSubtitle(t("账户级网址跳转规则", "Account URL redirects"))
      .task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: t("添加列表…", "Add list…"), resume: true) {
          adding = true
        }.disabled(busy)
      }
      .alert(t("创建重定向列表", "Create redirect list"), isPresented: $adding) {
        TextField(
          t("列表名称（小写字母、数字、下划线）", "Name (lowercase letters, digits, underscores)"), text: $name)
        TextField(t("描述", "Description"), text: $description)
        Button(t("创建", "Create")) { Task { await create() } }
        Button(t("取消", "Cancel"), role: .cancel) {}
      }
  }
  private func listName(_ list: TNItem) -> some View {
    VStack(alignment: .leading) {
      Text(list.name).font(.headline)
      if let note = list.value["description"] as? String, !note.isEmpty {
        Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
      }
    }
  }

  private func itemCount(_ list: TNItem) -> some View {
    let count = (list.value["num_items"] as? Int)?.formatted() ?? "—"
    return Text(t("\(count) 条重定向", "\(count) redirects")).font(.caption.monospacedDigit())
  }

  private func modified(_ list: TNItem) -> some View {
    let stamp = list.value["modified_on"] as? String ?? "—"
    return Text(t("更新于 ", "Updated ") + listDate(stamp, locale: locale))
      .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
  }

  private func ruleState(_ list: TNItem) -> (String, Color) {
    let matches = rules?.filter {
      let parameters = $0["action_parameters"] as? [String: Any]
      return (parameters?["from_list"] as? [String: Any])?["name"] as? String == list.name
    } ?? []
    if matches.contains(where: { $0["enabled"] as? Bool == true }) {
      return (t("规则已启用", "Rule enabled"), .green)
    }
    if !matches.isEmpty && matches.allSatisfy({ $0["enabled"] as? Bool == false }) {
      return (t("规则已暂停", "Rule paused"), .orange)
    }
    if let refs = list.value["num_referencing_filters"] as? Int {
      return refs == 0 ? (t("未关联规则", "No linked rule"), .secondary)
        : (t("已引用", "Referenced"), .blue)
    }
    return (t("状态未知", "Unknown"), .secondary)
  }

  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      lists = try await tnList(api, path: base).filter { $0.value["kind"] as? String == "redirect" }
      rules = nil
      if !lists.isEmpty {
        do {
          let data = try await api.request("GET", "/accounts/\(accountID)/rulesets/phases/http_request_redirect/entrypoint")
          rules = try TNJSON.result(data)["rules"] as? [[String: Any]]
        } catch {
          // 仅有列表读取权限时仍展示引用情况，不能据此推断规则已启用。
          if Task.isCancelled { return }
          rules = nil
        }
      }
      loaded = true
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func create() async {
    guard !busy else { return }
    busy = true
    do {
      guard api.allowWrites, name.range(of: "^[a-z0-9_]+$", options: .regularExpression) != nil
      else { throw TNError(message: "Invalid list name") }
      _ = try await api.request(
        "POST", base,
        body: TNJSON.data(["name": name, "description": description, "kind": "redirect"]))
      name = ""
      description = ""
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
}
struct BRDetail: View {
  let api: API
  let accountID: String
  let list: TNItem
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var rows: [[String: Any]] = []
  @State private var description = ""
  @State private var error: String?
  @State private var busy = false
  @State private var adding = false
  @State private var editor: Int?
  @State private var itemText = "{}"
  @State private var removeIndex: Int?
  @State private var deleteList = false
  @State private var showEditor = false
  @State private var sourceURL = ""
  @State private var targetURL = ""
  @State private var statusCode = 301
  @State private var includeSubdomains = false
  @State private var subpathMatching = false
  @State private var preserveQuery = false
  @State private var preservePath = true
  @State private var entryComment = ""
  @State private var advanced = false
  @State private var metadata: [String: Any]?
  @State private var ruleset: [String: Any]?
  @State private var pendingRule: String?
  private var base: String { "/accounts/\(accountID)" }
  private var path: String { base + "/rules/lists/" + list.id }
  private var rule: [String: Any]? {
    (ruleset?["rules"] as? [[String: Any]])?.first { $0["ref"] as? String == "cfdeck_" + list.id }
  }
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if let error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
      if busy { ProgressView() }
      if metadata != nil {
        ListMetricStrip(metrics: [
          (t("重定向条目", "Redirect entries"), rows.count.formatted()),
          (t("CFDeck 规则", "CFDeck rule"), rule == nil ? t("未绑定", "Not attached")
            : rule?["enabled"] as? Bool == true ? t("已启用", "Enabled") : t("已暂停", "Paused")),
        ])
      }
      Section(t("列表", "List")) {
        LabeledContent(t("名称", "Name"), value: list.name)
        TextField(t("描述", "Description"), text: $description)
        WriteButton(api: api, title: t("保存描述", "Save description"), icon: "checkmark") {
          Task { await updateDescription() }
        }.disabled(busy)
      }
      Section(t("流量规则", "Traffic rule")) {
        if let rule {
          Text(rule["enabled"] as? Bool == true ? t("已启用", "Enabled") : t("已暂停", "Paused"))
          Button(t("切换启用状态…", "Toggle rule…")) { pendingRule = "toggle" }
          Button(t("解除规则绑定…", "Detach rule…"), role: .destructive) { pendingRule = "detach" }
        } else {
          Text(t("此列表未绑定 CFDeck 规则", "No CFDeck rule is attached"))
          Button(t("绑定并启用规则…", "Attach and enable rule…")) { pendingRule = "attach" }
        }
      }.disabled(!api.allowWrites || busy)
      Section(t("重定向条目", "Redirect entries")) {
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
          Button {
            editEntry(row, index: index)
          } label: {
            let redirect = row["redirect"] as? [String: Any] ?? [:]
            VStack(alignment: .leading) {
              Text(redirect["source_url"] as? String ?? "").font(.headline)
              Text("→ " + (redirect["target_url"] as? String ?? "")).font(.caption).foregroundStyle(.secondary)
              if let code = redirect["status_code"] as? Int {
                Text("HTTP \(code)").font(.caption.monospaced()).foregroundStyle(.secondary)
              }
            }
          }.swipeActions {
            Button(t("删除", "Delete"), role: .destructive) { removeIndex = index }.disabled(
              !api.allowWrites || busy)
          }.contextMenu {
            Button(t("编辑…", "Edit…"), systemImage: "pencil") { editEntry(row, index: index) }
            Button(t("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
              removeIndex = index
            }.disabled(!api.allowWrites || busy)
          }
        }
        if !busy && rows.isEmpty && error == nil {
          Text(t("没有重定向条目", "No redirect entries")).foregroundStyle(.secondary)
        }
        WriteButton(api: api, title: t("添加条目…", "Add entry…"), resume: true) {
          addEntry()
        }.disabled(busy)
      }
      Button(t("删除列表…", "Delete list…"), role: .destructive) { deleteList = true }.disabled(
        !api.allowWrites || busy)
    }.navigationTitle(list.name).task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: t("添加条目…", "Add entry…"), resume: true) { addEntry() }
          .disabled(busy)
      }
      .sheet(isPresented: $showEditor) {
        NavigationStack {
          Form {
            ReadOnlyNotice(api: api)
            Section {
              TextField(t("来源网址", "Source URL"), text: $sourceURL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
              TextField(t("目标网址", "Target URL"), text: $targetURL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
              Picker(t("重定向状态码", "Redirect status"), selection: $statusCode) {
                Text(t("301 永久重定向", "301 Permanent")).tag(301)
                Text(t("302 临时重定向", "302 Temporary")).tag(302)
                Text(t("307 临时重定向（保留方法）", "307 Temporary, preserve method")).tag(307)
                Text(t("308 永久重定向（保留方法）", "308 Permanent, preserve method")).tag(308)
              }
            }
            Section(t("匹配与转发", "Matching and forwarding")) {
              Toggle(t("匹配子域名", "Include subdomains"), isOn: $includeSubdomains)
              Toggle(t("匹配子路径", "Match subpaths"), isOn: $subpathMatching)
              Toggle(t("保留查询参数", "Preserve query string"), isOn: $preserveQuery)
              Toggle(t("保留路径后缀", "Preserve path suffix"), isOn: $preservePath)
              TextField(t("备注（可选）", "Comment (optional)"), text: $entryComment)
            }
            Toggle(t("高级 JSON", "Advanced JSON"), isOn: $advanced)
              .onChange(of: advanced) { _, enabled in
                if enabled { itemText = TNJSON.pretty(entryFields()) }
              }
            if advanced {
              TextEditor(text: $itemText).font(.body.monospaced()).frame(minHeight: 300)
            }
            if let error { Text(error).foregroundStyle(.red) }
            if busy { ProgressView() }
          }.navigationTitle(t("重定向", "Redirect"))
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(t("取消", "Cancel")) { showEditor = false }.disabled(busy)
              }
              ToolbarItem(placement: .confirmationAction) {
                Button(t("保存", "Save")) { Task { await saveItem() } }.disabled(
                  busy || !api.allowWrites)
              }
            }
        }
      }
      .confirmationDialog(
        t("删除此条目？", "Delete entry?"),
        isPresented: Binding(get: { removeIndex != nil }, set: { if !$0 { removeIndex = nil } })
      ) {
        if let index = removeIndex {
          Button(t("删除", "Delete"), role: .destructive) {
            Task {
              var next = rows
              next.remove(at: index)
              await replace(next)
            }
          }
        }
      }
      .confirmationDialog(t("删除列表？", "Delete list?"), isPresented: $deleteList) {
        Button(t("删除", "Delete"), role: .destructive) { Task { await removeList() } }
      } message: {
        Text(t("请先解除规则绑定", "Detach associated rules first"))
      }
      .confirmationDialog(
        t("更改重定向规则？", "Change redirect rule?"),
        isPresented: Binding(get: { pendingRule != nil }, set: { if !$0 { pendingRule = nil } })
      ) {
        if let action = pendingRule {
          Button(t("应用更改", "Apply changes"), role: action == "detach" ? .destructive : nil) {
            Task { await changeRule(action) }
          }
        }
      } message: {
        Text(t("操作会改变进入此列表的流量", "This changes traffic routing for the list"))
      }
  }
  private func items() async throws -> [[String: Any]] {
    var all: [[String: Any]] = []
    var cursor = ""
    var seen: Set<String> = []
    while true {
      var query = ["per_page": "500"]
      if !cursor.isEmpty { query["cursor"] = cursor }
      let root = try TNJSON.root(await api.request("GET", path + "/items", query: query))
      guard let result = root["result"] as? [[String: Any]] else {
        throw TNError(message: "Invalid list items")
      }
      all += result
      cursor =
        ((root["result_info"] as? [String: Any])?["cursors"] as? [String: String])?["after"] ?? ""
      if cursor.isEmpty { return all }
      guard seen.insert(cursor).inserted else {
        throw TNError(message: "Pagination did not advance")
      }
    }
  }
  private func entrypoint() async throws -> [String: Any]? {
    try await Self.entrypoint(api: api, base: base)
  }
  private static func entrypoint(api: API, base: String) async throws -> [String: Any]? {
    do {
      return try TNJSON.result(
        await api.request("GET", base + "/rulesets/phases/http_request_redirect/entrypoint"))
    } catch {
      // Only a genuine not-found can be treated as an absent ruleset.
      if (error as? DeckError)?.status == 404 { return nil }
      throw error
    }
  }
  private func load() async {
    do {
      rows = try await items()
      let metadata = try TNJSON.result(await api.request("GET", path))
      self.metadata = metadata
      description = metadata["description"] as? String ?? ""
      ruleset = try await entrypoint()
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  private func editEntry(_ row: [String: Any], index: Int?) {
    let redirect = row["redirect"] as? [String: Any] ?? [:]
    editor = index
    sourceURL = redirect["source_url"] as? String ?? ""
    targetURL = redirect["target_url"] as? String ?? ""
    statusCode = redirect["status_code"] as? Int ?? 301
    includeSubdomains = redirect["include_subdomains"] as? Bool ?? false
    subpathMatching = redirect["subpath_matching"] as? Bool ?? false
    preserveQuery = redirect["preserve_query_string"] as? Bool ?? false
    preservePath = redirect["preserve_path_suffix"] as? Bool ?? true
    entryComment = row["comment"] as? String ?? ""
    itemText = TNJSON.pretty(row.filter { $0.key == "redirect" || $0.key == "comment" })
    advanced = false
    error = nil
    showEditor = true
  }
  private func addEntry() { editEntry([:], index: nil) }
  private func entryFields() -> [String: Any] {
    var redirect =
      editor.flatMap { rows.indices.contains($0) ? rows[$0]["redirect"] as? [String: Any] : nil }
      ?? [:]
    redirect["source_url"] = sourceURL.trimmed
    redirect["target_url"] = targetURL.trimmed
    redirect["status_code"] = statusCode
    redirect["include_subdomains"] = includeSubdomains
    redirect["subpath_matching"] = subpathMatching
    redirect["preserve_query_string"] = preserveQuery
    redirect["preserve_path_suffix"] = preservePath
    return ["redirect": redirect, "comment": entryComment]
  }
  private func updateDescription() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites, let metadata else { throw DeckError.denied }
      let latest = try TNJSON.result(await api.request("GET", path))
      guard TNJSON.equal(latest, metadata) else { throw DeckError.conflict }
      _ = try await api.request("PUT", path, body: TNJSON.data(["description": description]))
      await load()
    } catch { self.error = error.localizedDescription }
  }
  private func saveItem() async {
    guard !busy else { return }
    do {
      let raw = advanced ? itemText.data(using: .utf8) : try TNJSON.data(entryFields())
      guard api.allowWrites, let raw,
        let object = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
        let redirect = object["redirect"] as? [String: Any],
        let source = redirect["source_url"] as? String, !source.isEmpty,
        let target = redirect["target_url"] as? String,
        let url = URLComponents(string: target), ["http", "https"].contains(url.scheme ?? ""),
        url.host?.isEmpty == false,
        [301, 302, 307, 308].contains(redirect["status_code"] as? Int ?? 301)
      else { throw TNError(message: t("重定向 URL 无效", "Invalid redirect URLs")) }
      var next = rows
      if let editor { next[editor] = object } else { next.append(object) }
      await replace(next)
      if error == nil { showEditor = false }
    } catch { self.error = error.localizedDescription }
  }
  private func replace(_ next: [[String: Any]]) async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      guard api.allowWrites, rows.count <= 500, next.count <= 500 else {
        throw TNError(message: t("最多编辑 500 条记录", "Editing is limited to 500 entries"))
      }
      let latest = try await items()
      guard NSArray(array: latest).isEqual(to: rows) else {
        throw TNError(message: t("列表已变化，请刷新", "List changed. Refresh first"))
      }
      let known: Set<String> = ["id", "created_on", "modified_on", "redirect", "comment"]
      guard (rows + next).allSatisfy({ Set($0.keys).isSubset(of: known) }) else {
        throw TNError(message: "Unknown list item fields. Edit in Cloudflare to preserve them")
      }
      let values = next.map { $0.filter { $0.key == "redirect" || $0.key == "comment" } }
      let result = try TNJSON.result(
        await api.request("PUT", path + "/items", body: TNJSON.data(values)))
      guard let operation = result["operation_id"] as? String else {
        throw TNError(message: "Operation was not confirmed. Refresh before retrying")
      }
      try await wait(operation)
      await load()
    } catch { self.error = error.localizedDescription }
  }
  private func wait(_ operation: String) async throws {
    for _ in 0..<60 {
      let result = try TNJSON.result(
        await api.request("GET", base + "/rules/lists/bulk_operations/" + operation))
      let status = result["status"] as? String ?? ""
      if status == "completed" { return }
      if status == "failed" { throw TNError(message: TNJSON.pretty(result)) }
      try await Task.sleep(for: .seconds(1))
    }
    throw TNError(message: "Operation is still pending. Refresh before retrying")
  }
  static func deleteList(api: API, accountID: String, list: TNItem, locale: Locale) async throws {
      let base = "/accounts/" + accountID
      let path = base + "/rules/lists/" + list.id.segment
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let set = try await entrypoint(api: api, base: base)
      let rules = set?["rules"] as? [[String: Any]] ?? []
      guard
        !rules.contains(where: {
          (($0["action_parameters"] as? [String: Any])?["from_list"] as? [String: Any])?["name"]
            as? String == list.name
        })
      else { throw TNError(message: locale.t("列表仍被规则引用", "List is still referenced by a rule")) }
      _ = try await api.request("DELETE", path)
  }
  private func removeList() async {
    do {
      try await Self.deleteList(api: api, accountID: accountID, list: list, locale: locale)
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
  private func changeRule(_ action: String) async {
    busy = true
    defer { busy = false }
    do {
      guard api.allowWrites else { throw TNError(message: "Read only") }
      let latest = try await entrypoint()
      guard TNJSON.equal(latest ?? [:], ruleset ?? [:]) else {
        throw TNError(message: t("规则已变化，请刷新", "Rules changed. Refresh first"))
      }
      let reference = "cfdeck_" + list.id
      let definition: [String: Any] = [
        "ref": reference, "description": "CFDeck " + list.name, "enabled": true,
        "action": "redirect",
        "expression": "http.request.full_uri in $" + list.name,
        "action_parameters": ["from_list": ["name": list.name, "key": "http.request.full_uri"]],
      ]
      if action == "attach" {
        if let id = latest?["id"] as? String {
          _ = try await api.request(
            "POST", base + "/rulesets/" + id + "/rules", body: TNJSON.data(definition))
        } else {
          _ = try await api.request(
            "POST", base + "/rulesets",
            body: TNJSON.data([
              "name": "CFDeck redirects", "kind": "root", "phase": "http_request_redirect",
              "rules": [definition],
            ]))
        }
      } else {
        guard let setID = latest?["id"] as? String, let rule, let ruleID = rule["id"] as? String,
          rule["action"] as? String == "redirect",
          rule["expression"] as? String == definition["expression"] as? String,
          TNJSON.equal(
            rule["action_parameters"] as? [String: Any] ?? [:],
            definition["action_parameters"] as? [String: Any] ?? [:])
        else { throw TNError(message: "Only unmodified CFDeck rules can be changed") }
        let rulePath = base + "/rulesets/" + setID + "/rules/" + ruleID
        if action == "detach" {
          _ = try await api.request("DELETE", rulePath)
        } else {
          var body = definition
          body["enabled"] = !(rule["enabled"] as? Bool ?? false)
          _ = try await api.request("PATCH", rulePath, body: TNJSON.data(body))
        }
      }
      await load()
    } catch { self.error = error.localizedDescription }
  }
}
