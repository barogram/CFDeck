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
  @State private var refreshDomains = false
  @State private var message: String?
  @State private var editor: DNSHit?
  @State private var adding: Zone?
  @State private var choosingDomain = false
  @State private var addingSite = false
  @State private var loaded = false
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
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var filterWidth: CGFloat = 0
  @State private var lookup: DNSHit?

  private func filterLabel(_ title: String, _ value: String, active: Bool) -> some View {
    HStack(spacing: 6) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.caption).foregroundStyle(.secondary)
        Text(value).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
        .foregroundStyle(active ? Color.orange : .secondary)
    }.padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 50)
      .background((active ? Color.orange : .secondary).opacity(0.09), in: .rect(cornerRadius: 14))
      .contentShape(.rect)
  }

  private func filterOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      if selected {
        Label(title, systemImage: "checkmark")
      } else {
        Text(title)
      }
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var filters: some View {
    let wide = filterWidth >= (zone == nil ? 775 : 545) && !typeSize.isAccessibilitySize
    let stacked = filterWidth < 285 || typeSize.isAccessibilitySize
    let layout = wide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
    let pair = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    return layout {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(text("搜索名称或内容", "Search name or content"), text: $search)
          .textFieldStyle(.plain)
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
      }.padding(.horizontal, 12).frame(minHeight: wide ? 50 : 44)
        .background(.secondary.opacity(0.09), in: .rect(cornerRadius: 14))
      if zone == nil {
        Menu {
          filterOption(text("全部域名", "All domains"), selected: selectedZone.isEmpty) {
            selectedZone = ""
          }
          ForEach(zones) { site in
            filterOption(site.name, selected: selectedZone == site.id) { selectedZone = site.id }
          }
        } label: {
          filterLabel(
            text("域名", "Domain"), activeZone?.name ?? text("全部域名", "All domains"),
            active: activeZone != nil)
        }
        .accessibilityIdentifier("dnsDomainFilter")
        .onChange(of: selectedZone) {
          selection.removeAll()
          Task { await load() }
        }
      }
      pair {
        Menu {
          filterOption(text("全部类型", "All types"), selected: kind.isEmpty) { kind = "" }
          ForEach(DNSRules.types, id: \.self) { type in
            filterOption(type, selected: kind == type) { kind = type }
          }
        } label: {
          filterLabel(
            text("类型", "Type"), kind.isEmpty ? text("全部类型", "All types") : kind,
            active: !kind.isEmpty)
        }
        .accessibilityIdentifier("dnsTypeFilter")
        .onChange(of: kind) {
          selection.removeAll()
          Task { await load() }
        }
        Menu {
          filterOption(text("全部", "All"), selected: proxyFilter == nil) { proxyFilter = nil }
          filterOption(text("已代理", "Proxied"), selected: proxyFilter == true) { proxyFilter = true }
          filterOption(text("仅 DNS", "DNS only"), selected: proxyFilter == false) { proxyFilter = false }
        } label: {
          let value = proxyFilter.map { $0 ? text("已代理", "Proxied") : text("仅 DNS", "DNS only") }
          filterLabel(
            text("代理状态", "Proxy status"), value ?? text("全部", "All"), active: proxyFilter != nil)
        }
        .accessibilityIdentifier("dnsProxyFilter")
        .onChange(of: proxyFilter) { selection.removeAll() }
      }.frame(width: wide ? min(420, max(290, filterWidth * 0.36)) : nil)
    }
    .menuIndicator(.hidden).menuOrder(.fixed).buttonStyle(.plain)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      filterWidth = $0
    }
  }

  @ViewBuilder private func recordInfo(_ record: DNSRecord) -> some View {
    let content = record.content ?? record.data.map { String(describing: $0) } ?? ""
    let ttl = record.ttl == 1 ? text("自动", "Auto") : String(record.ttl)
    if filterWidth >= 690 && !typeSize.isAccessibilitySize {
      HStack(spacing: 12) {
        Text(record.type).font(.caption.monospaced().bold()).frame(width: 56)
          .padding(.vertical, 5).background(.secondary.opacity(0.1), in: .rect(cornerRadius: 7))
        Text(record.name).font(.body.weight(.medium)).lineLimit(2).truncationMode(.middle)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(content).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text("TTL \(ttl)").font(.caption.monospacedDigit()).frame(width: 80, alignment: .leading)
        proxyStatus(record).frame(width: 98, alignment: .leading)
      }.frame(minHeight: 36)
    } else {
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text(record.type).font(.caption.monospaced()).foregroundStyle(.secondary)
          Text(record.name).font(.headline).lineLimit(2).truncationMode(.middle)
        }
        Text(content).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(2)
        HStack {
          Text("TTL \(ttl)").font(.caption.monospacedDigit())
          proxyStatus(record)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder private func proxyStatus(_ record: DNSRecord) -> some View {
    if record.proxyStatus == true {
      Label(text("已代理", "Proxied"), systemImage: "cloud.fill").font(.caption)
        .accessibilityIdentifier("recordProxied").foregroundStyle(.orange)
    } else if record.proxyStatus == false {
      Text(text("仅 DNS", "DNS only")).font(.caption).foregroundStyle(.secondary)
    }
  }
  private var needsSite: Bool { zone == nil && zones.isEmpty && loaded && message == nil }
  private var addButton: some View {
    WriteButton(
      api: api, title: needsSite ? text("添加站点…", "Add site…") : text("添加记录…", "Add record…"),
      resume: true
    ) {
      if needsSite {
        addingSite = true
      } else if let activeZone {
        adding = activeZone
      } else {
        choosingDomain = true
      }
    }.disabled(loading || (!needsSite && activeZone == nil && zones.isEmpty))
  }
  var body: some View {
    let results = visibleHits
    List {
      Section { filters.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
      ReadOnlyNotice(api: api)
      if let message { Section { Text(message).foregroundStyle(.orange).textSelection(.enabled) } }
      if loading { ProgressView() }
      if !results.isEmpty && !loading {
        ListMetricStrip(metrics: [
          (text("匹配记录", "Matches"), results.count.formatted()),
          (text("已代理", "Proxied"), results.filter { $0.record.proxyStatus == true }.count.formatted()),
          (text("仅 DNS", "DNS only"), results.filter { $0.record.proxyStatus == false }.count.formatted()),
        ])
      }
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
          recordInfo(hit.record).contentShape(.rect).onTapGesture { editor = hit }
          Menu {
            Button(text("检查公开解析…", "Check public DNS…"), systemImage: "network") { lookup = hit }
            Button(text("编辑…", "Edit…"), systemImage: "pencil") { editor = hit }
            if hit.record.proxiable == true {
              Button(text("切换代理…", "Toggle proxy…"), systemImage: "cloud") {
                editor = hit
              }
            }
            Button(text("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
              deleting = hit
            }.disabled(!api.allowWrites)
          } label: {
            Image(systemName: "ellipsis.circle")
          }
          if api.allowWrites {
            RowTrash(name: hit.record.name) { deleting = hit }.disabled(loading)
          }
        }.swipeActions {
          Button(text("删除", "Delete"), role: .destructive) { deleting = hit }.disabled(
            !api.allowWrites)
        }
      }
      if loaded && !loading && results.isEmpty && message == nil {
        if needsSite || (search.trimmed.isEmpty && kind.isEmpty && proxyFilter == nil) {
          EmptyResource(
            title: needsSite
              ? text("没有可用站点", "No sites available") : text("没有 DNS 记录", "No DNS records"),
            systemImage: "point.3.connected.trianglepath.dotted"
          ) {
            addButton
          }
        } else {
          ContentUnavailableView(
            text("没有符合条件的记录", "No matching records"),
            systemImage: "line.3.horizontal.decrease.circle")
        }
      }
    }
    .navigationTitle(zone?.name ?? text("DNS 记录", "DNS records"))

    .navigationBarTitleDisplayMode(.inline)
    .navigationSubtitle(
      loading
        ? text("正在查询…", "Searching…")
        : text("\(results.count) 条记录", "\(results.count) records")
          + (api.allowWrites ? "" : text(" · 只读", " · Read only"))
    )
    .refreshable { await load(refresh: true) }
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          Task { await load(refresh: true) }
        } label: {
          Image(systemName: "arrow.clockwise")
        }.disabled(loading)
        addButton.accessibilityIdentifier("addDNS")
        Menu {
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
          Label(text("更多操作", "More actions"), systemImage: "ellipsis.circle")
        }
      }
    }
    .confirmationDialog(
      text("选择目标域名", "Choose a domain"), isPresented: $choosingDomain, titleVisibility: .visible
    ) {
      ForEach(zones) { target in
        Button(target.name) { adding = target }
      }
    }
    .sheet(item: $editor) { hit in
      NavigationStack {
        DNSEditor(api: api, zone: hit.zone, original: hit.record) { Task { await load() } }
      }
    }
    .sheet(isPresented: $addingSite) {
      ResourceEditor(endpoint: Endpoint(.zones, api: api), row: nil) {
        Task { await load(refresh: true) }
      }
    }
    .sheet(item: $adding) { target in
      NavigationStack {
        DNSEditor(api: api, zone: target, original: nil) { Task { await load() } }
      }
    }
    .sheet(item: $lookup) { hit in
      PublicDNSCheck(name: hit.record.name, type: hit.record.type, proxy: api.proxy)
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
      let info = response.result_info
      let pageSize = info?.per_page ?? (path == "/zones" ? 50 : 100)
      if response.result.isEmpty || info?.total_pages.map({ page >= $0 }) == true
        || info?.total_count.map({ page * max(1, pageSize) >= $0 }) == true
        || (info?.total_pages == nil && info?.total_count == nil
          && response.result.count < pageSize)
      {
        return values
      }
      page += 1
    }
  }
  private func load(refresh: Bool = false) async {
    if refresh { refreshDomains = true }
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
      if zone == nil && (zones.isEmpty || refreshDomains) {
        refreshDomains = false
        zones = try await all("/zones")
        if !selectedZone.isEmpty && activeZone == nil { selectedZone = "" }
      }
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
      guard !Task.isCancelled, !pendingSearch else { return }
      hits = next
      loaded = true
      selection = []
      if !failures.isEmpty {
        message =
          text("部分域名的 DNS 记录未能加载\n", "Could not load DNS records for some domains\n")
          + failures.joined(separator: "\n")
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
      ReadOnlyNotice(api: api)
      Section(zone.name) {
        Picker(t("类型", "Type"), selection: $type) {
          ForEach(DNSRules.types, id: \.self) { Text($0).tag($0) }
        }.disabled(original != nil)
        VStack(alignment: .leading, spacing: 5) {
          Text(t("名称，如 @、blog 或完整域名", "Name, such as @, blog or a full domain")).font(.caption).foregroundStyle(.secondary)
          TextField(t("名称，如 @、blog 或完整域名", "Name, such as @, blog or a full domain"), text: $name)
        }
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        if let expanded = try? DNSRules.owner(name, zone: zone.name) {
          Text(expanded).font(.caption.monospaced()).foregroundStyle(.secondary)
        }
        if DNSRules.structuredTypes.contains(type) {
          Text(t("记录 data JSON", "Record data JSON")).font(.caption)
          TextEditor(text: $structured).font(.body.monospaced()).frame(minHeight: 180)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          Text(
            DNSRules.dataGuide(
              type: type, english: locale.language.languageCode?.identifier == "en")
          )
          .font(.footnote).foregroundStyle(.secondary)
          Link(
            t("Cloudflare 字段说明", "Cloudflare field reference"),
            destination: URL(
              string: "https://developers.cloudflare.com/api/dns/records/methods/create/")!
          )
          .font(.footnote)
        } else {
          VStack(alignment: .leading, spacing: 5) {
            Text(t("内容", "Content")).font(.caption).foregroundStyle(.secondary)
            TextField(t("内容", "Content"), text: $content, axis: .vertical)
          }.accessibilityIdentifier(
            "recordContent"
          ).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        VStack(alignment: .leading, spacing: 5) {
          Text("TTL").font(.caption).foregroundStyle(.secondary)
          TextField("TTL", value: $ttl, format: .number)
        }
        Text(t("1 为自动，其他值为秒", "1 means automatic, other values are seconds")).font(.caption)
          .foregroundStyle(.secondary)
        if ["A", "AAAA", "CNAME"].contains(type) {
          Toggle(t("Cloudflare 代理", "Cloudflare proxy"), isOn: $proxy)
        }
        if type == "MX" || type == "URI" {
          VStack(alignment: .leading, spacing: 5) {
            Text(t("优先级", "Priority")).font(.caption).foregroundStyle(.secondary)
            TextField(t("优先级", "Priority"), value: $priority, format: .number)
          }
        }
      }
      Section(t("备注与标签", "Comment and tags")) {
        VStack(alignment: .leading, spacing: 5) {
          Text(t("备注", "Comment")).font(.caption).foregroundStyle(.secondary)
          TextField(t("备注", "Comment"), text: $comment, axis: .vertical)
        }
        VStack(alignment: .leading, spacing: 5) {
          Text(t("标签，每行一个 name:value", "Tags, one name:value per line")).font(.caption).foregroundStyle(.secondary)
          TextField(
          t("标签，每行一个 name:value", "Tags, one name:value per line"), text: $tags, axis: .vertical)
        }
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
    .onChange(of: type) { _, next in
      guard original == nil else { return }
      structured = DNSRules.dataTemplate(type: next)
      if !["A", "AAAA", "CNAME"].contains(next) { proxy = false }
    }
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
        ReadOnlyNotice(api: api)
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
