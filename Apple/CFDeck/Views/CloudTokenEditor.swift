import SwiftUI

struct CloudTokenEditor: View {
  let account: Account
  let service: TokenService
  let original: JSON?
  let changed: () -> Void
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var groups: [PermissionGroup] = []
  @State private var names: [String: String] = [:]
  @State private var draft = TokenDraft()
  @State private var editing: TokenPolicy?
  @State private var error = ""
  @State private var review = false
  @State private var confirm = false
  @State private var busy = false
  @State private var secret = ""

  private var ownerTitle: String {
    service.owner == .account ? l.t("账户令牌", "Account token") : l.t("用户令牌", "User token")
  }
  private var title: String {
    original == nil ? l.t("创建令牌", "Create token") : l.t("编辑令牌", "Edit token")
  }

  var body: some View {
    NavigationStack {
      Form {
        if busy { ProgressView() }
        if !groups.isEmpty {
          Section {
            LabeledContent(ownerTitle, value: account.label)
            TextField(l.t("用途或名称", "Purpose or name"), text: $draft.name)
              .accessibilityIdentifier("cloudTokenName")
          }
          policyList
          validity
          Section {
            TextField(
              l.t("仅允许这些网段", "Allow only these networks"), text: $draft.includeIPs, axis: .vertical)
            TextField(
              l.t("排除这些网段", "Exclude these networks"), text: $draft.excludeIPs, axis: .vertical)
          } header: {
            Text(l.t("来源 IP 限制", "Client IP restrictions"))
          } footer: {
            Text(
              l.t(
                "可选，每行一个 CIDR 网段，例如 192.0.2.8/32",
                "Optional. Enter one CIDR per line, e.g. 192.0.2.8/32."))
          }
          Button(l.t("核对授权", "Review permissions")) { preview() }
            .accessibilityIdentifier("reviewCloudToken")
        }
        if !error.isEmpty {
          Text(error).foregroundStyle(.red).font(.callout)
          if groups.isEmpty { Button(l.t("重试", "Retry")) { Task { await load() } } }
        }
      }
      .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("下一步", "Next")) { preview() }.disabled(groups.isEmpty)
        }
      }
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .navigationDestination(isPresented: $review) { reviewPage }
      .sheet(item: $editing) { policy in
        TokenPolicyEditor(
          service: service, account: account, groups: groups, rule: policy, names: $names
        ) { updated in
          if let i = draft.policies.firstIndex(where: { $0.id == updated.id }) {
            draft.policies[i] = updated
          } else {
            draft.policies.append(updated)
          }
        }
      }
      .task { if groups.isEmpty { await load() } }
    }.interactiveDismissDisabled(busy || !secret.isEmpty)
  }

  private var policyList: some View {
    Section(l.t("授权策略", "Permission policies")) {
      ForEach(draft.policies) { policy in
        HStack {
          Button {
            editing = policy
          } label: {
            summary(policy)
          }.buttonStyle(.borderless)
          Spacer()
          Button(l.t("移除策略", "Remove policy"), systemImage: "minus.circle", role: .destructive) {
            draft.policies.removeAll { $0.id == policy.id }
          }.buttonStyle(.borderless).labelStyle(.iconOnly)
        }
      }
      Button(l.t("添加策略…", "Add policy…"), systemImage: "plus") {
        editing = TokenPolicy(scope: .account, resources: [account.accountID])
      }.accessibilityIdentifier("addPolicy")
      Menu(l.t("从常用权限开始", "Start with common permissions"), systemImage: "list.bullet.rectangle") {
        preset("DNS", .zone, "DNS")
        preset("Pages", .account, "Pages")
        preset("Workers", .account, "Workers Scripts")
        preset(l.t("Worker 路由", "Worker routes"), .zone, "Workers Routes")
      }
    }
  }

  private func preset(_ title: String, _ scope: PermissionScope, _ prefix: String) -> some View {
    Menu(title) {
      ForEach(["Read", "Write"], id: \.self) { access in
        let selected = groups.first { group in
          group.scopes.contains(scope) && group.selectable
            && [prefix + " " + access, "Cloudflare " + prefix + " " + access].contains(group.name)
        }
        Button(access == "Read" ? l.t("只读", "Read") : l.t("编辑", "Write")) {
          guard let selected else { return }
          editing = TokenPolicy(
            scope: scope, resources: scope == .account ? [account.accountID] : [],
            permissions: [selected.id])
        }.disabled(selected == nil)
      }
    }
  }

  private func summary(_ rule: TokenPolicy) -> some View {
    let labels = rule.permissions.map { id in groups.first { $0.id == id }?.name ?? id }
    return PolicySummary(policy: rule, labels: labels, account: account, names: names)
  }

  private var validity: some View {
    Section(l.t("有效期", "Validity")) {
      Toggle(
        l.t("指定生效时间", "Schedule activation"),
        isOn: Binding(
          get: { draft.starts != nil }, set: { draft.starts = $0 ? Date() : nil }))
      if let start = draft.starts {
        DatePicker(
          l.t("生效", "Starts"), selection: Binding(get: { start }, set: { draft.starts = $0 }))
      }
      Toggle(
        l.t("设置到期时间", "Set expiration"),
        isOn: Binding(
          get: { draft.expires != nil },
          set: { draft.expires = $0 ? Date().addingTimeInterval(30 * 86400) : nil }))
      if let expiry = draft.expires {
        DatePicker(
          l.t("到期", "Expires"), selection: Binding(get: { expiry }, set: { draft.expires = $0 }))
      }
    }
  }

  private var reviewPage: some View {
    List {
      Section {
        LabeledContent(ownerTitle, value: draft.name.trimmed)
        if service.owner == .account { LabeledContent(l.t("账户", "Account"), value: account.label) }
        LabeledContent(
          l.t("生效", "Starts"), value: draft.starts?.formatted() ?? l.t("立即", "Immediately"))
        LabeledContent(
          l.t("到期", "Expires"), value: draft.expires?.formatted() ?? l.t("永不过期", "Never"))
        if !draft.includeIPs.trimmed.isEmpty {
          LabeledContent(l.t("允许", "Allow"), value: draft.includeIPs)
        }
        if !draft.excludeIPs.trimmed.isEmpty {
          LabeledContent(l.t("拒绝", "Deny"), value: draft.excludeIPs)
        }
      }
      Section(l.t("提交后的全部权限", "All permissions after saving")) {
        ForEach(draft.policies) { summary($0) }
      }
      if draft.policies.contains(where: { !$0.deny && $0.target != .selected }) {
        Label(
          l.t("此授权也将覆盖范围内未来新增的资源", "Includes future resources in the selected scope"),
          systemImage: "exclamationmark.triangle"
        ).foregroundStyle(.orange)
      }
      if let payload = try? draft.payload(
        owner: service.owner, accountID: account.accountID, groups: groups)
      {
        DisclosureGroup(l.t("查看策略 JSON", "View policy JSON")) {
          Text(payload.pretty).font(.caption.monospaced()).textSelection(.enabled)
        }
      }
      Section {
        if busy { ProgressView() }
        if !error.isEmpty { Text(error).foregroundStyle(.red).font(.callout) }
        Button(original == nil ? title + "…" : l.t("保存修改…", "Save changes…")) { confirm = true }
          .accessibilityIdentifier("submitCloudToken")
      }
    }.disabled(busy).navigationBarBackButtonHidden(busy)
      .navigationTitle(l.t("核对授权", "Review permissions"))
      .alert(title, isPresented: $confirm) {
        Button(l.t("确认", "Confirm")) { Task { await submit() } }
        Button(l.t("取消", "Cancel"), role: .cancel) {}
      } message: {
        Text(
          original == nil
            ? l.t("创建后请立即保存密钥", "Save the secret as soon as it is created.")
            : l.t(
              "此令牌现有的权限、有效期和 IP 限制将被替换",
              "This replaces the token's policies, validity and IP restrictions."))
      }
      .sheet(isPresented: Binding(get: { !secret.isEmpty }, set: { if !$0 { secret = "" } })) {
        TokenSecret(value: secret) {
          secret = ""
          changed()
          dismiss()
        }
      }
  }

  private func preview() {
    do {
      _ = try draft.payload(owner: service.owner, accountID: account.accountID, groups: groups)
      error = ""
      review = true
    } catch { self.error = error.localizedDescription }
  }

  private func load() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      if let original {
        draft = try TokenDraft(snapshot: original, accountID: account.accountID)
      } else {
        draft.expires = Date().addingTimeInterval(30 * 86400)
      }
      groups = try await service.permissions()
      error = ""
    } catch { self.error = error.localizedDescription }
  }

  private func submit() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      if let original {
        try await service.update(original, draft: draft, groups: groups)
        changed()
        dismiss()
      } else {
        secret = try await service.create(draft, groups: groups)
      }
    } catch { self.error = error.localizedDescription }
  }
}
