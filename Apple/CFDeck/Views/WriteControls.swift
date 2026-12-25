import SwiftUI

struct EmptyResource<Actions: View>: View {
  let title: String
  let systemImage: String
  @ViewBuilder let actions: Actions

  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(title).font(.headline)
      actions.labelStyle(.titleAndIcon).buttonStyle(.bordered)
        .controlSize(.large).fixedSize(horizontal: false, vertical: true)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 18)
  }
}

struct WriteButton: View {
  let api: any WriteSource
  let title: String
  var icon = "plus"
  // 只有打开编辑器一类的本地动作可以继续，远端操作仍需用户另行确认。
  var resume = false
  let action: () -> Void
  @State private var configuring = false
  @State private var granted = false

  var body: some View {
    Button(title, systemImage: icon, role: icon == "trash" ? .destructive : nil) {
      if api.allowWrites { action() } else { configuring = true }
    }
    .sheet(
      isPresented: $configuring,
      onDismiss: {
        let shouldContinue = granted && resume && api.allowWrites
        granted = false
        if shouldContinue { action() }
      }
    ) {
      WriteSettings(permission: api.permission) { granted = true }
    }
  }
}

struct ReadOnlyNotice: View {
  let api: any WriteSource
  @Environment(\.locale) private var l
  @Environment(Session.self) private var session

  var body: some View {
    if !api.allowWrites {
      let name = api.permission.map { session.name(for: $0, locale: l) } ?? ""
      WriteButton(
        api: api,
        title: [name, l.t("本机只读", "Read-only on this device"), l.t("修改设置…", "Change settings…")]
          .filter { !$0.isEmpty }.joined(separator: " · "), icon: "lock"
      ) {}.font(.footnote).buttonStyle(.borderless)
    }
  }
}

extension Session {
  fileprivate func name(for permission: WriteAccess, locale l: Locale) -> String {
    switch permission.target {
    case .connection(let kind): return kind.rawValue
    case .token(let id):
      guard let token = active?.tokens.first(where: { $0.id == id }) else { return "" }
      if !token.label.trimmed.isEmpty { return token.label }
      return token.isDefault ? l.t("默认 Token", "Default token") : l.t("专用 Token", "Dedicated token")
    }
  }
}

private struct WriteSettings: View {
  let permission: WriteAccess?
  let didSave: () -> Void
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var allowed = false
  @State private var error = ""

  var body: some View {
    NavigationStack {
      Form {
        if let permission, let account = session.active, account.id == permission.owner,
          account.writeAccess[permission.target] === permission
        {
          Section {
            LabeledContent(l.t("账户", "Account"), value: account.label)
            LabeledContent(l.t("凭证", "Credential"), value: session.name(for: permission, locale: l))
            if case .token(let id) = permission.target {
              let services = Product.allCases.filter { account.token(for: $0)?.id == id }
              if services.count > 3 {
                DisclosureGroup(
                  l.t("适用服务（\(services.count)）", "Applies to \(services.count) services")
                ) {
                  ForEach(services) { service in Text(service.rawValue) }
                }
              } else {
                LabeledContent(
                  l.t("适用服务", "Applies to"),
                  value: services.map(\.rawValue).joined(separator: l.t("、", ", ")))
              }
            }
          }
          Section {
            Toggle(l.t("允许修改资源", "Allow resource changes"), isOn: $allowed)
              .accessibilityIdentifier("allowLocalWrites")
          } footer: {
            Text(
              l.t(
                "此设置对使用该凭证的所有服务生效。云端权限保持不变。",
                "This applies to all services using this credential. Provider permissions stay unchanged."
              ))
          }
          if !error.isEmpty { Text(error).foregroundStyle(.red) }
        } else {
          Text(l.t("凭证已更改，请返回账户设置检查", "Credential changed. Check account settings."))
        }
      }
      .navigationTitle(l.t("本机写入设置", "Local write settings"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(l.t("取消", "Cancel")) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("保存", "Save")) {
            guard let permission, allowed else { return }
            do {
              try session.permit(permission)
              didSave()
              dismiss()
            } catch { self.error = error.localizedDescription }
          }.disabled(!allowed).accessibilityIdentifier("saveAccess")
        }
      }
    }
  }
}
