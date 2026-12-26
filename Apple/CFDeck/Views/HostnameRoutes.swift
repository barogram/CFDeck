import SwiftUI

struct HostnameRoutes: View {
  let api: API
  @Environment(\.locale) private var l
  @State private var rows: [JSON] = []
  @State private var busy = false
  @State private var error = ""
  @State private var loaded = false
  @State private var editor: HostnameRouteEditorItem?
  @State private var removing: JSON?
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      if !error.isEmpty { Text(error).foregroundStyle(.orange) }
      if loaded {
        ListMetricStrip(metrics: [
          (l.t("路由", "Routes"), rows.count.formatted()),
          (l.t("精确匹配", "Exact matches"), rows.filter { $0["match_type"] == "exact" }.count.formatted()),
          (l.t("关联隧道", "Linked tunnels"), Set(rows.map { $0["tunnel_id"].string }.filter { !$0.isEmpty }).count.formatted()),
        ])
      }
      ForEach(rows, id: \.self) { row in
        HStack {
          Button {
            editor = HostnameRouteEditorItem(original: row)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(row["hostname"].string).font(.headline)
              Text(
                (row["match_type"] == "exact"
                  ? l.t("仅此主机名", "Exact hostname") : l.t("包含子域名", "Include subdomains")) + " · "
                  + row.first("tunnel_name", "tunnel_id")
              )
              .font(.caption).foregroundStyle(.secondary)
              if !row["comment"].string.isEmpty {
                Text(row["comment"].string).font(.caption).foregroundStyle(.secondary)
              }
            }
          }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
          if api.allowWrites { RowTrash(name: row["hostname"].string) { removing = row }.disabled(busy) }
        }.contextMenu {
          Button(l.t("编辑…", "Edit…"), systemImage: "pencil") {
            editor = HostnameRouteEditorItem(original: row)
          }
          Button(l.t("删除…", "Delete…"), systemImage: "trash", role: .destructive) { removing = row }
            .disabled(!api.allowWrites || busy)
        }.swipeActions {
          Button(l.t("删除…", "Delete…"), role: .destructive) { removing = row }.disabled(
            !api.allowWrites || busy)
        }
      }
      if busy { ProgressView() }
      if rows.isEmpty && !busy && error.isEmpty {
        EmptyResource(title: l.t("没有私有主机名路由", "No private hostname routes"), systemImage: "network")
        {
          WriteButton(api: api, title: l.t("添加路由…", "Add route…"), resume: true) {
            editor = HostnameRouteEditorItem(original: nil)
          }
        }
      }
    }.navigationTitle(l.t("私有主机名路由", "Private hostname routes"))
      .navigationSubtitle(l.t("通过 Tunnel 访问私有主机名", "Route private hostnames through a tunnel"))
      .task { await load() }.refreshable { await load() }
      .toolbar {
        WriteButton(api: api, title: l.t("添加路由…", "Add route…"), resume: true) {
          editor = HostnameRouteEditorItem(original: nil)
        }.disabled(busy)
      }
      .sheet(item: $editor) { item in
        HostnameRouteForm(api: api, draft: PrivateHostnameRoute(original: item.original)) {
          verified in
          await load()
          if !verified {
            error = l.t("变更已提交，请刷新核对路由", "Change submitted. Refresh to check the route.")
          }
        }
      }
      .confirmationDialog(
        l.t("删除此路由？", "Delete this route?"),
        isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
        titleVisibility: .visible
      ) {
        Button(l.t("删除", "Delete"), role: .destructive) {
          if let row = removing { Task { await remove(row) } }
        }
      } message: {
        Text(removing?["hostname"].string ?? "")
      }
  }
  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      rows = try await NetworkList.read(
        api: api, path: api.root + "/zerotrust/routes/hostname", query: ["is_deleted": "false"])
      loaded = true
      error = ""
    } catch { self.error = error.localizedDescription }
  }
  private func remove(_ row: JSON) async {
    guard !busy else { return }
    busy = true
    do {
      try await PrivateHostnameRoute.remove(api: api, original: row)
      removing = nil
      busy = false
      await load()
    } catch {
      busy = false
      self.error = error.localizedDescription
    }
  }
}

private struct HostnameRouteEditorItem: Identifiable {
  let id = UUID()
  let original: JSON?
}

private struct HostnameRouteForm: View {
  let api: API
  @State var draft: PrivateHostnameRoute
  let refresh: (Bool) async -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var tunnels: [JSON] = []
  @State private var busy = false
  @State private var error = ""
  @State private var confirm = false
  var body: some View {
    NavigationStack {
      Form {
        ReadOnlyNotice(api: api)
        VStack(alignment: .leading, spacing: 5) {
          Text(l.t("私有主机名", "Private hostname")).font(.caption).foregroundStyle(.secondary)
          TextField(l.t("私有主机名", "Private hostname"), text: $draft.hostname)
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        Picker(l.t("匹配方式", "Match type"), selection: $draft.matchType) {
          Text(l.t("仅此主机名", "Exact hostname")).tag("exact")
          Text(l.t("包含子域名", "Include subdomains")).tag("suffix")
        }
        Picker(l.t("目标隧道", "Destination tunnel"), selection: $draft.tunnelID) {
          Text(l.t("选择隧道", "Choose a tunnel")).tag("")
          if !draft.tunnelID.isEmpty
            && !tunnels.contains(where: { $0["id"].string == draft.tunnelID })
          {
            Text(draft.tunnelID).tag(draft.tunnelID)
          }
          ForEach(tunnels, id: \.self) { Text($0["name"].string).tag($0["id"].string) }
        }
        VStack(alignment: .leading, spacing: 5) {
          Text(l.t("备注（可选）", "Comment (optional)")).font(.caption).foregroundStyle(.secondary)
          TextField(l.t("备注（可选）", "Comment (optional)"), text: $draft.comment, axis: .vertical)
        }
        if !error.isEmpty { Text(error).foregroundStyle(.red) }
        if busy { ProgressView() }
      }.navigationTitle(
        draft.original == nil ? l.t("添加路由", "Add route") : l.t("编辑路由", "Edit route")
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(l.t("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          WriteButton(api: api, title: l.t("保存…", "Save…"), icon: "checkmark") {
            do {
              _ = try draft.body()
              confirm = true
            } catch { self.error = error.localizedDescription }
          }.disabled(busy)
        }
      }
      .confirmationDialog(
        l.t("保存路由？", "Save route?"), isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(l.t("保存", "Save")) { Task { await save() } }
      } message: {
        Text(draft.hostname + " → " + draft.tunnelID)
      }
      .task {
        do {
          tunnels = try await NetworkList.read(
            api: api, path: api.root + "/cfd_tunnel", query: ["is_deleted": "false"])
        } catch { self.error = error.localizedDescription }
      }
    }.interactiveDismissDisabled(busy)
  }
  private func save() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let (_, verified) = try await draft.save(api: api)
      await refresh(verified)
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
