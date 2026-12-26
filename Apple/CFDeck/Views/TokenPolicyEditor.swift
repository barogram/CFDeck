import SwiftUI

extension PermissionScope {
  func title(_ l: Locale) -> String {
    switch self {
    case .account: return l.t("账户", "Account")
    case .zone: return l.t("站点", "Zone")
    case .user: return l.t("用户", "User")
    }
  }
}

struct PolicySummary: View {
  let policy: TokenPolicy
  let labels: [String]
  let account: Account
  var names: [String: String] = [:]
  @Environment(\.locale) private var l

  private var scope: String {
    switch policy.target {
    case .accountZones: return account.label + l.t(" 的全部站点", " · All zones")
    case .everywhere:
      return policy.scope == .account
        ? l.t("所有账户", "All accounts")
        : l.t("所有账户下的全部站点", "Every zone in every account")
    case .selected:
      if policy.resources.isEmpty { return l.t("尚未选择资源", "Choose resources") }
      return policy.resources.sorted().map { id in
        if policy.scope == .account && id == account.accountID {
          return account.label + " · " + String(id.suffix(6))
        }
        return names[id] ?? id
      }.joined(separator: " · ")
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label(
          policy.deny ? l.t("拒绝", "Deny") : l.t("允许", "Allow"),
          systemImage: policy.deny ? "minus.circle" : "checkmark.circle"
        )
        .foregroundStyle(policy.deny ? Color.red : .green)
        Text(policy.scope.title(l)).foregroundStyle(.secondary)
      }.font(.subheadline.weight(.medium))
      Text(scope).font(.callout).foregroundStyle(.primary)
      Text(labels.sorted().joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
    }.padding(.vertical, 3)
  }
}

struct TokenPolicyEditor: View {
  let service: TokenService
  let account: Account
  let groups: [PermissionGroup]
  @State var rule: TokenPolicy
  @Binding var names: [String: String]
  let save: (TokenPolicy) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var l
  @State private var manualID = ""
  @State private var sites = [JSON]()
  @State private var page = 0
  @State private var more = true
  @State private var loading = false
  @State private var error = ""
  @State private var filter = ""

  private var applicable: [PermissionGroup] {
    groups.filter { $0.scopes.contains(rule.scope) }
  }
  private var scopes: [PermissionScope] {
    service.owner == .account ? [.account, .zone] : PermissionScope.allCases
  }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker(l.t("资源类型", "Resource type"), selection: $rule.scope) {
            ForEach(scopes, id: \.self) { scope in Text(scope.title(l)).tag(scope) }
          }.pickerStyle(.segmented).onChange(of: rule.scope) { _, scope in
            rule.permissions = []
            rule.target = .selected
            rule.resources = scope == .account ? [account.accountID] : []
            manualID = ""
            error = ""
          }
          Picker(l.t("策略", "Effect"), selection: $rule.deny) {
            Text(l.t("允许", "Allow")).tag(false)
            Text(l.t("拒绝", "Deny")).tag(true)
          }
        }
        Section(l.t("权限", "Permissions")) {
          NavigationLink {
            PermissionPicker(groups: applicable, selection: $rule.permissions)
          } label: {
            LabeledContent(l.t("选择权限", "Choose permissions"), value: String(rule.permissions.count))
          }.accessibilityIdentifier("policyPermissions")
          ForEach(applicable.filter { rule.permissions.contains($0.id) }) { group in
            HStack {
              Text(group.name).font(.callout)
              Spacer()
              Button(l.t("移除", "Remove"), systemImage: "minus.circle") {
                rule.permissions.remove(group.id)
              }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
          }
        }
        Section(l.t("资源范围", "Resource scope")) {
          if rule.scope == .zone || (rule.scope == .account && service.owner == .user) {
            Picker(l.t("范围", "Scope"), selection: $rule.target) {
              Text(l.t("仅选中项", "Selected only")).tag(TokenPolicy.Target.selected)
              if rule.scope == .zone {
                Text(l.t("本账户全部站点", "All zones in this account")).tag(
                  TokenPolicy.Target.accountZones)
              }
              if service.owner == .user {
                Text(
                  rule.scope == .zone
                    ? l.t("所有账户的全部站点", "All zones across accounts")
                    : l.t("所有账户", "All accounts")
                ).tag(TokenPolicy.Target.everywhere)
              }
            }
          }
          if rule.target == .selected {
            resourceChoices
          } else if !rule.deny {
            Label(
              l.t("将包含范围内未来新增的资源", "Includes future resources in this scope"),
              systemImage: "exclamationmark.triangle"
            ).font(.footnote).foregroundStyle(.orange)
          }
          if !error.isEmpty { Text(error).foregroundStyle(.red).font(.footnote) }
        }
      }
      .navigationTitle(l.t("授权策略", "Permission policy")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("完成", "Done")) {
            do {
              _ = try rule.payload(
                owner: service.owner, accountID: account.accountID, groups: groups)
              save(rule)
              dismiss()
            } catch { self.error = error.localizedDescription }
          }.disabled(
            rule.permissions.isEmpty || (rule.target == .selected && rule.resources.isEmpty))
        }
      }
    }
  }

  @ViewBuilder private var resourceChoices: some View {
    if rule.scope == .account && service.owner == .account {
      LabeledContent(account.label, value: account.accountID).font(.caption.monospaced())
    } else {
      ForEach(rule.resources.sorted(), id: \.self) { id in
        Button {
          rule.resources.remove(id)
        } label: {
          Label(
            names[id] ?? (id == account.accountID ? account.label : id),
            systemImage: "checkmark.circle.fill")
        }
      }
      if rule.scope == .zone {
        if !sites.isEmpty {
          TextField(l.t("筛选站点", "Filter zones"), text: $filter)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        ForEach(
          sites.filter {
            !rule.resources.contains($0["id"].string)
              && (filter.isEmpty || $0["name"].string.localizedCaseInsensitiveContains(filter))
          }, id: \.self
        ) { zone in
          Button {
            rule.resources.insert(zone["id"].string)
          } label: {
            Label(zone["name"].string, systemImage: "circle").foregroundStyle(.primary)
          }
        }
        if more {
          Button(l.t("载入站点", "Load zones")) { Task { await loadZones() } }.disabled(loading)
        }
      } else if rule.scope == .user {
        Button(l.t("读取当前用户 ID", "Get my user ID")) { Task { await loadUser() } }.disabled(loading)
      } else if !rule.resources.contains(account.accountID) {
        Button(l.t("添加当前账户", "Add current account")) { rule.resources.insert(account.accountID) }
      }
      HStack {
        TextField(rule.scope.title(l) + " ID", text: $manualID)
          .textInputAutocapitalization(.never).autocorrectionDisabled().font(.callout.monospaced())
        Button(l.t("添加", "Add")) {
          if rule.scope == .user { rule.resources = [] }
          rule.resources.insert(manualID.trimmed.lowercased())
          manualID = ""
          error = ""
        }.disabled(!TokenPolicy.validID(manualID.trimmed)).buttonStyle(.borderless)
      }
      if loading { ProgressView() }
    }
  }

  private func loadZones() async {
    loading = true
    defer { loading = false }
    do {
      let result = try await Endpoint(.zones, api: account.api(.domains) ?? service.api).page(
        page + 1)
      guard rule.scope == .zone else { return }
      let previous = sites.count
      for zone in result.rows where TokenPolicy.validID(zone["id"].string) {
        let id = zone["id"].string
        if !sites.contains(where: { $0["id"].string == id }) { sites.append(zone) }
        names[id] = zone["name"].string
      }
      more = result.more && sites.count > previous
      page += 1
      error = ""
    } catch { self.error = error.localizedDescription }
  }

  private func loadUser() async {
    loading = true
    defer { loading = false }
    do {
      let id = try await service.api.json("GET", "/user")["id"].string
      guard rule.scope == .user else { return }
      guard TokenPolicy.validID(id) else { throw DeckError.unexpected }
      rule.resources = [id]
      error = ""
    } catch { self.error = error.localizedDescription }
  }
}

private struct PermissionPicker: View {
  let groups: [PermissionGroup]
  @Binding var selection: Set<String>
  @Environment(\.locale) private var l
  @State private var search = ""
  @State private var selectedOnly = false
  @State private var category = ""
  private var matches: [PermissionGroup] {
    groups.filter { group in
      (!selectedOnly || selection.contains(group.id))
        && (category.isEmpty || group.category == category)
        && (search.isEmpty || group.name.localizedCaseInsensitiveContains(search)
          || group.id.localizedCaseInsensitiveContains(search))
    }
  }
  var body: some View {
    List {
      ListMetricStrip(metrics: [
        (l.t("权限", "Permissions"), groups.count.formatted()),
        (l.t("已选择", "Selected"), selection.count.formatted()),
        (l.t("当前结果", "Matches"), matches.count.formatted()),
      ])
      Section {
        Picker(l.t("产品分类", "Category"), selection: $category) {
          Text(l.t("全部", "All")).tag("")
          ForEach(Set(groups.map(\.category)).sorted().filter { !$0.isEmpty }, id: \.self) { key in
            Text(key.replacingOccurrences(of: "_", with: " ").capitalized).tag(key)
          }
        }
        Toggle(l.t("仅看已选", "Selected only") + " · \(selection.count)", isOn: $selectedOnly)
      }
      ForEach(matches) { group in
        Button {
          if selection.contains(group.id) {
            selection.remove(group.id)
          } else {
            selection.insert(group.id)
          }
        } label: {
          HStack {
            Image(systemName: selection.contains(group.id) ? "checkmark.circle.fill" : "circle")
            VStack(alignment: .leading, spacing: 4) {
              Text(group.name).foregroundStyle(.primary)
              if !group.selectable {
                Text(l.t("当前凭证不可授予", "Unavailable to this credential"))
                  .foregroundStyle(.secondary).font(.caption)
              }
            }
          }
        }.disabled(!group.selectable && !selection.contains(group.id))
      }
      if matches.isEmpty { ContentUnavailableView.search(text: search) }
    }
    .searchable(text: $search, prompt: l.t("按名称或 ID 搜索权限", "Search permissions by name or ID"))
    .navigationTitle(l.t("选择权限", "Choose permissions")).navigationBarTitleDisplayMode(.inline)
  }
}
