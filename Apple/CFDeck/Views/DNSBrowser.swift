import SwiftUI
import UniformTypeIdentifiers

struct DNSBrowser: View {
  let api: API
  let zone: Zone?
  @Environment(\.locale) private var locale
  @State private var zones: [Zone] = []
  @State private var selectedZone = ""
  @State private var hits: [DNSHit] = []
  @State private var search = ""
  @State private var kind = ""
  @State private var proxyFilter: Bool?
  @State private var loading = false
  @State private var pendingSearch = false
  @State private var message: String?
  @State private var editor: DNSHit?
  @State private var adding = false
  @State private var deleting: DNSHit?
  @State private var selection: Set<String> = []
  @State private var batchDelete = false
  @State private var batchProxy: Bool?
  @State private var transfer = false
  @State private var exported: URL?
  private var english: Bool { locale.language.languageCode?.identifier == "en" }
  private func text(_ zh: String, _ en: String) -> String { english ? en : zh }
  private var activeZone: Zone? { zone ?? zones.first { $0.id == selectedZone } }
  private var visibleHits: [DNSHit] {
    guard let proxyFilter else { return hits }
    return hits.filter { $0.record.proxyStatus == proxyFilter }
  }
  var body: some View {
    let results = visibleHits
    List {
      Section {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(text("搜索名称或内容", "Search name or content"), text: $search)
            .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
            .accessibilityIdentifier("dnsSearch").onSubmit { Task { await load() } }
          if !search.isEmpty {
            Button {
              search = ""
              Task { await load() }
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel(
              text("清除", "Clear"))
          }
        }
        if zone == nil {
          Picker(text("域名", "Domain"), selection: $selectedZone) {
            Text(text("全部域名", "All domains")).tag("")
            ForEach(zones) { Text($0.name).tag($0.id) }
          }.onChange(of: selectedZone) { _, _ in Task { await load() } }
        }
        Picker(text("类型", "Type"), selection: $kind) {
          Text(text("全部类型", "All types")).tag("")
          ForEach(DNSRules.types, id: \.self) { Text($0).tag($0) }
        }.onChange(of: kind) { _, _ in Task { await load() } }
        Picker(text("代理状态", "Proxy status"), selection: $proxyFilter) {
          Text(text("全部", "All")).tag(nil as Bool?)
          Text(text("已代理", "Proxied")).tag(true as Bool?)
          Text(text("仅 DNS", "DNS only")).tag(false as Bool?)
        }
        .pickerStyle(.menu).accessibilityIdentifier("dnsProxyFilter")
        .onChange(of: proxyFilter) { selection.removeAll() }
      }
      if let message { Section { Text(message).foregroundStyle(.orange).textSelection(.enabled) } }
      if loading { ProgressView() }
      ForEach(results) { hit in
        HStack {
          if api.allowWrites {
            Button {
              if selection.contains(hit.id) {
                selection.remove(hit.id)
              } else {
                selection.insert(hit.id)
              }
            } label: {
              Image(systemName: selection.contains(hit.id) ? "checkmark.circle.fill" : "circle")
            }.buttonStyle(.plain)
          }
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(hit.record.type).font(.caption.monospaced()).foregroundStyle(.secondary)
              Text(hit.record.name).font(.headline).lineLimit(2)
            }
            Text(hit.record.content ?? hit.record.data.map { String(describing: $0) } ?? "")
              .font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(2)
            HStack {
              Text(hit.record.ttl == 1 ? "TTL Auto" : "TTL \(hit.record.ttl)")
              if hit.record.proxyStatus == true {
                Label(text("已代理", "Proxied"), systemImage: "cloud.fill").accessibilityIdentifier(
                  "recordProxied"
                ).foregroundStyle(.orange)
              } else if hit.record.proxyStatus == false {
                Text(text("仅 DNS", "DNS only")).foregroundStyle(.secondary)
              }
            }.font(.caption)
          }.onTapGesture { editor = hit }
          Spacer()
          Menu {
            Button(text("编辑…", "Edit…"), systemImage: "pencil") { editor = hit }.disabled(
              !api.allowWrites)
            if hit.record.proxiable == true {
              Button(text("切换代理…", "Toggle proxy…"), systemImage: "cloud") { editor = hit }
                .disabled(!api.allowWrites)
            }
            Button(text("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
              deleting = hit
            }.disabled(!api.allowWrites)
          } label: {
            Image(systemName: "ellipsis.circle")
          }
        }.swipeActions {
          Button(text("删除", "Delete"), role: .destructive) { deleting = hit }.disabled(
            !api.allowWrites)
        }
      }
      if !loading && results.isEmpty && message == nil {
        ContentUnavailableView(
          text("没有符合条件的记录", "No matching records"),
          systemImage: "line.3.horizontal.decrease.circle")
      }
    }
    .navigationTitle(zone?.name ?? text("DNS 记录", "DNS records"))

    .refreshable { await load() }
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          Task { await load() }
        } label: {
          Image(systemName: "arrow.clockwise")
        }.disabled(loading)
        Menu {
          Button(text("添加记录…", "Add record…"), systemImage: "plus") { adding = true }.disabled(
            activeZone == nil || !api.allowWrites)
          Button(text("导入 / 导出…", "Import / Export…"), systemImage: "arrow.up.arrow.down") {
            transfer = true
          }.disabled(activeZone == nil)
          Button(text("为所选记录开启代理…", "Enable proxy for selection…")) { batchProxy = true }.disabled(
            selection.isEmpty || !api.allowWrites)
          Button(text("为所选记录关闭代理…", "Disable proxy for selection…")) { batchProxy = false }
            .disabled(selection.isEmpty || !api.allowWrites)
          Button(
            text("删除所选记录…", "Delete selected records…"), systemImage: "trash", role: .destructive
          ) { batchDelete = true }.disabled(selection.isEmpty || !api.allowWrites)
        } label: {
          Image(systemName: "plus.circle")
        }
      }
    }
    .sheet(item: $editor) { hit in
      NavigationStack {
        DNSEditor(api: api, zone: hit.zone, original: hit.record) { Task { await load() } }
      }
    }
    .sheet(isPresented: $adding) {
      if let activeZone {
        NavigationStack {
          DNSEditor(api: api, zone: activeZone, original: nil) { Task { await load() } }
        }
      }
    }
    .sheet(isPresented: $transfer) {
      if let activeZone {
        NavigationStack { DNSTransfer(api: api, zone: activeZone) { Task { await load() } } }
      }
    }
    .confirmationDialog(
      text("删除记录？", "Delete record?"),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      if let deleting {
        Button(deleting.record.name, role: .destructive) { Task { await remove([deleting]) } }
      }
    } message: {
      Text(text("删除后解析会停止，DNS 缓存可能仍然存在", "Resolution will stop after cached responses expire"))
    }
    .confirmationDialog(
      text("删除 \(selection.count) 条记录？", "Delete \(selection.count) records?"),
      isPresented: $batchDelete
    ) {
      Button(text("删除所选记录", "Delete selected records"), role: .destructive) {
        let entries = results.filter { selection.contains($0.id) }
        Task { await remove(entries) }
      }
    }
    .confirmationDialog(
      text("更改所选记录的代理？", "Change proxy for selected records?"),
      isPresented: Binding(get: { batchProxy != nil }, set: { if !$0 { batchProxy = nil } })
    ) {
      Button(text("应用更改", "Apply changes")) {
        if let enabled = batchProxy { Task { await changeProxy(enabled) } }
      }
    } message: {
      Text(text("只更改支持代理的记录", "Only records supporting proxy will be changed"))
    }
    .task { await load() }
  }
  private func changeProxy(_ enabled: Bool) async {
    guard api.allowWrites else { return }
    loading = true
    var failures: [String] = []
    let entries = visibleHits.filter { selection.contains($0.id) && $0.record.proxiable == true }
    for hit in entries {
      do {
        try await dnsVerifyZone(api, hit.zone)
        let path = "/zones/\(hit.zone.id)/dns_records/\(hit.record.id)"
        let latest = try JSONDecoder().decode(
          DNSEnvelope<DNSRecord>.self, from: await api.request("GET", path)
        ).result
        guard latest == hit.record else {
          throw DNSError(message: text("记录已被修改，请刷新", "Record changed. Refresh first"))
        }
        let body = try JSONSerialization.data(withJSONObject: ["proxied": enabled, "ttl": 1])
        _ = try await api.request("PATCH", path, body: body)
      } catch { failures.append("\(hit.record.name) · \(error.localizedDescription)") }
    }
    loading = false
    await load()
    if !failures.isEmpty { message = failures.joined(separator: "\n") }
  }
  private func all<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> [T]
  {
    var values: [T] = []
    var page = 1
    while true {
      try Task.checkCancellation()
      var q = query
      q["page"] = String(page)
      q["per_page"] = path == "/zones" ? "50" : "100"
      let response = try JSONDecoder().decode(
        DNSEnvelope<[T]>.self, from: await api.request("GET", path, query: q))
      values += response.result
      if response.result.isEmpty || page >= (response.result_info?.total_pages ?? page) {
        return values
      }
      page += 1
    }
  }
  private func load() async {
    if loading {
      pendingSearch = true
      return
    }
    loading = true
    message = nil
    defer {
      loading = false
      if pendingSearch {
        pendingSearch = false
        Task { await load() }
      }
    }
    let requestedName = search.trimmed
    let requestedKind = kind
    do {
      if zone == nil { zones = try await all("/zones") }
      let targets = activeZone.map { [$0] } ?? zones
      var next: [DNSHit] = []
      var failures: [String] = []
      for target in targets {
        if pendingSearch || Task.isCancelled { return }
        var query: [String: String] = [:]
        if !requestedName.isEmpty { query["search"] = requestedName }
        if !requestedKind.isEmpty { query["type"] = requestedKind }
        do {
          let rows: [DNSRecord] = try await all("/zones/\(target.id)/dns_records", query: query)
          next += rows.map { DNSHit(zone: target, record: $0) }
        } catch { failures.append("\(target.name) · \(error.localizedDescription)") }
      }
      hits = next
      selection = []
      if !failures.isEmpty {
        message =
          text("部分域名的 DNS 记录未能加载\n", "Could not load DNS records for some domains\n") + failures.joined(separator: "\n")
      }
    } catch { message = error.localizedDescription }
  }
  private func remove(_ entries: [DNSHit]) async {
    guard api.allowWrites else { return }
    loading = true
    var failures: [String] = []
    for hit in entries {
      do {
        try await dnsVerifyZone(api, hit.zone)
        let path = "/zones/\(hit.zone.id)/dns_records/\(hit.record.id)"
        let now = try JSONDecoder().decode(
          DNSEnvelope<DNSRecord>.self, from: await api.request("GET", path)
        ).result
        guard now == hit.record else {
          throw DNSError(message: text("记录已被修改，请刷新", "Record changed. Refresh before deleting"))
        }
        _ = try await api.request("DELETE", path)
      } catch { failures.append("\(hit.record.name) · \(error.localizedDescription)") }
    }
    loading = false
    await load()
    if !failures.isEmpty { message = failures.joined(separator: "\n") }
  }
}
extension DNSHit: Equatable {
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.record == rhs.record }
}

struct DNSEditor: View {
  let api: API
  let zone: Zone
  let original: DNSRecord?
  let changed: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var type = "A"
  @State private var name = "@"
  @State private var content = ""
  @State private var ttl = 1
  @State private var proxy = false
  @State private var priority = 10
  @State private var comment = ""
  @State private var tags = ""
  @State private var structured = "{}"
  @State private var busy = false
  @State private var error: String?
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    Form {
      Section(zone.name) {
        Picker(t("类型", "Type"), selection: $type) {
          ForEach(DNSRules.types, id: \.self) { Text($0).tag($0) }
        }.disabled(original != nil)
        TextField(t("名称，如 @、blog 或完整域名", "Name, such as @, blog or a full domain"), text: $name)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        if let expanded = try? DNSRules.owner(name, zone: zone.name) {
          Text(expanded).font(.caption.monospaced()).foregroundStyle(.secondary)
        }
        if ["CAA", "SRV", "HTTPS", "SVCB"].contains(type) {
          Text(t("记录 data JSON", "Record data JSON")).font(.caption)
          TextEditor(text: $structured).font(.body.monospaced()).frame(minHeight: 120)
        } else {
          TextField(t("内容", "Content"), text: $content, axis: .vertical).accessibilityIdentifier(
            "recordContent"
          ).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        TextField("TTL", value: $ttl, format: .number)
        Text(t("1 为自动，其他值为秒", "1 means automatic, other values are seconds")).font(.caption)
          .foregroundStyle(.secondary)
        if ["A", "AAAA", "CNAME"].contains(type) {
          Toggle(t("Cloudflare 代理", "Cloudflare proxy"), isOn: $proxy)
        }
        if type == "MX" { TextField(t("优先级", "Priority"), value: $priority, format: .number) }
      }
      Section(t("备注与标签", "Comment and tags")) {
        TextField(t("备注", "Comment"), text: $comment, axis: .vertical)
        TextField(
          t("标签，每行一个 name:value", "Tags, one name:value per line"), text: $tags, axis: .vertical)
      }
      if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle(
      t(original == nil ? "添加记录" : "编辑记录", original == nil ? "Add record" : "Edit record")
    )
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(t("取消", "Cancel")) { dismiss() }.disabled(busy)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button(t("保存", "Save")) { Task { await save() } }.accessibilityIdentifier("saveDNS")
          .disabled(busy || !api.allowWrites)
      }
    }
    .interactiveDismissDisabled(busy)
    .onAppear {
      guard let original else { return }
      type = original.type
      name = original.name
      content = original.content ?? ""
      ttl = original.ttl
      proxy = original.proxied ?? false
      priority = original.priority ?? 10
      comment = original.comment ?? ""
      tags = (original.tags ?? []).joined(separator: "\n")
      if let data = original.data, let raw = try? JSONEncoder().encode(data) {
        structured = String(decoding: raw, as: UTF8.self)
      }
    }
  }
  private func save() async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      guard api.allowWrites else { throw DNSError(message: t("请先允许修改", "Enable changes first")) }
      try await dnsVerifyZone(api, zone)
      let body = try DNSRules.payload(
        type: type, name: name, content: content, ttl: ttl, proxied: proxy, priority: priority,
        comment: comment, tags: tags, structured: structured, zone: zone.name)
      var path = "/zones/\(zone.id)/dns_records"
      if let original {
        path += "/\(original.id)"
        let latest = try JSONDecoder().decode(
          DNSEnvelope<DNSRecord>.self, from: await api.request("GET", path)
        ).result
        guard latest == original else {
          throw DNSError(
            message: t(
              "记录已被其他客户端修改，请关闭并刷新后编辑", "Record changed in another client. Refresh before editing"))
        }
      }
      _ = try await api.request(original == nil ? "POST" : "PATCH", path, body: body)
      changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
struct DNSTextFile: FileDocument {
  static var readableContentTypes: [UTType] { [.plainText] }
  var text: String
  init(text: String) { self.text = text }
  init(configuration: ReadConfiguration) throws {
    text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: Data(text.utf8))
  }
}
struct DNSTransfer: View {
  let api: API
  let zone: Zone
  let changed: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var text = ""
  @State private var busy = false
  @State private var error: String?
  @State private var exporting = false
  @State private var importing = false
  @State private var confirm = false
  @State private var document = DNSTextFile(text: "")
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  var body: some View {
    Form {
      Section(t("导出 BIND 区域文件", "Export BIND zone file")) {
        Button(t("导出…", "Export…")) { Task { await export() } }.disabled(busy)
      }
      Section(t("导入 BIND 文件", "Import BIND file")) {
        Text(
          t(
            "导入会向当前域名添加仅 DNS 记录。请先检查文件，移除 SOA 和根域名 NS 记录，并避免已有名称",
            "Import adds DNS-only records. Review the file, remove SOA and apex NS records, and avoid existing names"
          ))
        Button(t("选择文件…", "Choose file…")) { importing = true }
        TextEditor(text: $text).font(.caption.monospaced()).frame(minHeight: 240)
        Button(t("检查并导入…", "Review and import…")) { confirm = true }.disabled(
          busy || text.isEmpty || !api.allowWrites)
      }
      if busy { ProgressView() }
      if let error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
    }.navigationTitle(zone.name)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(t("完成", "Done")) { dismiss() }.disabled(busy)
        }
      }
      .fileExporter(
        isPresented: $exporting, document: document, contentType: .plainText,
        defaultFilename: zone.name + ".txt"
      ) { result in
        if case .failure(let failure) = result { error = failure.localizedDescription }
      }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .data]) { result in
        do {
          let url = try result.get()
          let granted = url.startAccessingSecurityScopedResource()
          defer { if granted { url.stopAccessingSecurityScopedResource() } }
          let raw = try Data(contentsOf: url)
          guard raw.count <= 262144, let string = String(data: raw, encoding: .utf8) else {
            throw DNSError(message: "UTF-8 · 256 KiB maximum")
          }
          text = string
        } catch { self.error = error.localizedDescription }
      }
      .confirmationDialog(
        t("向此域名添加文件中的记录？", "Add the records in this file to this domain?"), isPresented: $confirm
      ) {
        Button(t("导入记录", "Import records")) { Task { await upload() } }
      } message: {
        Text(zone.name)
      }
  }
  private func export() async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      let data = try await api.request("GET", "/zones/\(zone.id)/dns_records/export")
      document = DNSTextFile(text: String(decoding: data, as: UTF8.self))
      exporting = true
    } catch { self.error = error.localizedDescription }
  }
  private func upload() async {
    busy = true
    error = nil
    defer { busy = false }
    do {
      guard api.allowWrites, text.utf8.count <= 262144 else {
        throw DNSError(message: "Import not allowed or file exceeds 256 KiB")
      }
      try await dnsVerifyZone(api, zone)
      // The endpoint adds records. Preserve the pasted file for review on an uncertain outcome.
      let boundary = UUID().uuidString
      var body =
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"zone.txt\"\r\nContent-Type: text/plain\r\n\r\n\(text)\r\n"
      body +=
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"proxied\"\r\n\r\nfalse\r\n--\(boundary)--\r\n"
      let raw = try await api.request(
        "POST", "/zones/\(zone.id)/dns_records/import", body: Data(body.utf8),
        contentType: "multipart/form-data; boundary=\(boundary)")
      let result = try JSONDecoder().decode(DNSEnvelope<DNSImportResult>.self, from: raw).result
      error = t(
        "已添加 \(result.recs_added) 条记录，共解析 \(result.total_records_parsed) 条",
        "Added \(result.recs_added) records out of \(result.total_records_parsed) parsed")
      text = ""
      changed()
    } catch { self.error = error.localizedDescription }
  }
}

struct DNSImportResult: Decodable {
  let recs_added: Int
  let total_records_parsed: Int
}

func dnsVerifyZone(_ api: API, _ zone: Zone) async throws {
  let raw = try await api.request("GET", "/zones/\(zone.id)")
  guard let root = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
    let result = root["result"] as? [String: Any],
    result["id"] as? String == zone.id,
    (result["account"] as? [String: Any])?["id"] as? String == api.accountID
  else {
    throw DNSError(message: "DNS zone does not belong to the selected account")
  }
}
