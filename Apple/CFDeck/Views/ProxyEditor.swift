import SwiftUI

struct ProxyEditor: View {
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss
  @State private var draft: AppProxy
  @State private var testing = false
  @State private var verified = false
  @State private var error: String?

  init(value: AppProxy?) {
    _draft = State(initialValue: value ?? AppProxy())
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(l.t("启用应用代理", "Use app proxy"), isOn: $draft.enabled)
            .accessibilityIdentifier("enableAppProxy")
        } footer: {
          Text(
            l.t(
              "开启后所有账户共用此代理。关闭后恢复各账户的代理设置。",
              "Applies to all accounts. Turn it off to restore individual account settings."))
        }
        if draft.enabled {
          Section {
            Picker(l.t("协议", "Protocol"), selection: $draft.kind) {
              ForEach(AppProxy.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            LabeledContent(l.t("主机", "Host")) {
              TextField(l.t("主机名或 IP", "Hostname or IP"), text: $draft.host)
                .keyboardType(.URL).accessibilityIdentifier("proxyHost")
            }
            LabeledContent(l.t("端口", "Port")) {
              TextField("1–65535", text: $draft.port)
                .keyboardType(.numberPad).accessibilityIdentifier("proxyPort")
            }
          } footer: {
            Text(
              l.t(
                "仅支持无需用户名和密码的代理。连接失败时不会自动直连。",
                "Use a proxy that needs no credentials. A failed proxy connection will not fall back to direct access."
              ))
          }
          .multilineTextAlignment(.trailing)
          Section {
            Button {
              testing = true
            } label: {
              HStack {
                Text(l.t("测试连接", "Test connection"))
                Spacer()
                if testing { ProgressView() }
                if verified {
                  Label(l.t("已连接", "Connected"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                }
              }
            }
          }
        }
        if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
      }
      .disabled(testing)
      .onChange(of: draft) {
        verified = false
        error = nil
      }
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .navigationTitle(l.t("应用代理", "App proxy")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(l.t("取消", "Cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("保存", "Save")) {
            do {
              if draft.enabled { try draft.validate() }
              try session.persist { $0.appProxy = draft }
              dismiss()
            } catch { self.error = error.localizedDescription }
          }.disabled(testing).accessibilityIdentifier("saveAppProxy")
        }
      }
      .task(id: testing) {
        guard testing else { return }
        error = nil
        verified = false
        defer { testing = false }
        do {
          try await draft.check()
          verified = true
        } catch {
          if !Task.isCancelled { self.error = error.localizedDescription }
        }
      }
    }
  }
}
