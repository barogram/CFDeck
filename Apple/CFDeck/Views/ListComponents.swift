import SwiftUI

struct ListMetricStrip: View {
  let metrics: [(String, String)]
  @Environment(\.dynamicTypeSize) private var type

  @Environment(\.horizontalSizeClass) private var size
  var body: some View {
    let narrow = size == .compact && (metrics.count > 3 || type >= .xxLarge)
    let columns = type.isAccessibilitySize ? 1 : narrow ? 2 : metrics.count
    LazyVGrid(
      columns: Array(
        repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading),
        count: max(1, columns)), spacing: 12
    ) {
      ForEach(metrics.indices, id: \.self) { index in
        let metric = metrics[index]
        VStack(alignment: .leading, spacing: 4) {
          Text(metric.0).font(.caption).foregroundStyle(.secondary)
          Text(metric.1).font(.headline.monospacedDigit()).minimumScaleFactor(0.8)
        }.accessibilityElement(children: .combine)
      }
    }.padding(.vertical, 4)
  }
}

struct ListStatus: View {
  let text: String
  let color: Color
  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
      Text(text).font(.caption.weight(.medium))
    }
  }
}

func listDate(_ raw: String, locale: Locale) -> String {
  if raw.count == 10 { return raw }
  let precise = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
  guard let date = (try? precise.parse(raw)) ?? (try? Date.ISO8601FormatStyle().parse(raw)) else {
    return raw
  }
  return date.formatted(.dateTime.year().month(.twoDigits).day().hour().minute().locale(locale))
}

struct RowTrash: View {
  let name: String
  let action: () -> Void
  @Environment(\.locale) private var l

  var body: some View {
    Button(role: .destructive, action: action) {
      Image(systemName: "trash").font(.body).frame(minWidth: 32, minHeight: 40)
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(l.t("删除", "Delete") + " " + name)
    .help(l.t("删除", "Delete") + " " + name + "…")
  }
}

struct ConfirmRowDeletion: View {
  let name: String
  let resource: String
  let remove: (String) async throws -> Void
  @Environment(\.locale) private var l
  @State private var showing = false
  @State private var confirmation = ""
  @State private var pending = false
  @State private var failure: String?

  var body: some View {
    if pending {
      ProgressView().frame(width: 32)
    } else {
      RowTrash(name: name) {
        confirmation = ""
        showing = true
      }
      .alert(l.t("删除", "Delete") + " " + resource + "?", isPresented: $showing) {
        TextField(name, text: $confirmation).textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button(l.t("删除", "Delete"), role: .destructive) {
          let typed = confirmation
          guard typed == name, !name.isEmpty else { return }
          pending = true
          Task {
            defer { pending = false }
            do { try await remove(typed) } catch { failure = error.localizedDescription }
          }
        }.disabled(confirmation != name || name.isEmpty)
        Button(l.t("取消", "Cancel"), role: .cancel) {}
      } message: {
        Text(l.t("输入以下名称以确认删除，操作无法撤销。\n", "Type the name to confirm permanent deletion.\n") + name)
      }
      .alert(l.t("删除未确认", "Deletion not confirmed"), isPresented: Binding(
        get: { failure != nil }, set: { if !$0 { failure = nil } }
      )) { Button(l.t("好", "OK")) { failure = nil } } message: { Text(failure ?? "") }
    }
  }
}

struct NetworkCountLabel: View {
  enum Collection: String {
    case routes = "/teamnet/routes"
    case hostnames = "/zerotrust/routes/hostname"
    case networks = "/teamnet/virtual_networks"
    case apps = "/access/apps"
    case tokens = "/access/service_tokens"
    case policies = "/access/policies"

    func count(api: API) async throws -> Int {
      let query = [.routes, .hostnames, .networks].contains(self) ? ["is_deleted": "false"] : [:]
      let rows = try await NetworkList.read(api: api, path: api.root + rawValue, query: query)
      // Access 应用接口还会返回 SaaS 等类型，数量与下一级列表保持一致。
      return self == .apps ? rows.filter { $0["type"].string == "self_hosted" }.count : rows.count
    }
  }

  let title: String
  let api: API
  let collection: Collection
  let revision: Int
  @State private var count: Int?
  @State private var failure: String?

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      Text(count?.formatted() ?? (failure == nil ? "…" : "—"))
        .monospacedDigit().foregroundStyle(.secondary)
        .help(failure ?? title)
    }
    .task(id: revision) {
      failure = nil
      do {
        let result = try await collection.count(api: api)
        guard !Task.isCancelled else { return }
        count = result
      } catch {
        guard !Task.isCancelled else { return }
        count = nil
        failure = error.localizedDescription
      }
    }
  }
}
