import SwiftUI

struct EmailDNSView: View {
  let mail: API
  let zone: Zone
  let refresh: () async -> Void
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @State private var snapshot: MailDNS?
  @State private var text = ""
  @State private var message = ""
  @State private var busy = false
  @State private var submitted = false
  @State private var confirm = false
  private var dns: API? { session.active?.api(.domains) }
  private var action: String {
    snapshot?.enabled == true
      ? l.t("停用邮件路由", "Disable Email Routing") : l.t("启用邮件路由", "Enable Email Routing")
  }

  var body: some View {
    List {
      if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
      if busy { ProgressView() }
      ReadOnlyNotice(api: mail)
      if let dns, dns.permission !== mail.permission { ReadOnlyNotice(api: dns) }
      if let snapshot, let dns {
        ListMetricStrip(metrics: [
          (l.t("邮件路由", "Routing"), snapshot.enabled ? l.t("已启用", "Enabled") : l.t("已停用", "Disabled")),
          (l.t("所需记录", "Required records"), snapshot.required.count.formatted()),
          (l.t("现有 MX 与 SPF", "Current MX & SPF"), snapshot.current.count.formatted()),
        ])
        records(l.t("所需记录", "Required records"), snapshot.required)
        records(l.t("现有 MX 与 SPF", "Current MX & SPF"), snapshot.current)
        if (try? snapshot.conflicts(in: zone.name)) != false {
          Text(
            l.t(
              "邮件记录存在冲突或不完整，请先在 Cloudflare 核对配置",
              "Mail records conflict or are incomplete. Review them in Cloudflare.")
          ).foregroundStyle(.orange)
        } else if dns.allowWrites && mail.allowWrites && !submitted {
          Section {
            Text(
              snapshot.enabled
                ? l.t(
                  "停用会移除邮件路由所需的 MX 记录，影响整个域名的收信。",
                  "Disabling removes routing MX records and affects incoming mail for the entire domain."
                )
                : l.t(
                  "启用会添加并锁定所需的 MX 和 SPF 记录。",
                  "Enabling adds and locks the required MX and SPF records."))
            Button(action + "…", role: .destructive) {
              text = ""
              confirm = true
            }.disabled(busy)
          }
        } else if !submitted {
          WriteButton(api: dns.allowWrites ? mail : dns, title: action + "…", icon: "checkmark") {
            if dns.allowWrites && mail.allowWrites {
              text = ""
              confirm = true
            }
          }.disabled(busy)
        }
      }
      Button(l.t("刷新", "Refresh")) { Task { await load() } }.disabled(busy)
    }.navigationTitle("MX / SPF")
      .task { await load() }
      .alert(action, isPresented: $confirm) {
        TextField(zone.name, text: $text).autocorrectionDisabled().textInputAutocapitalization(
          .never)
        Button(l.t("取消", "Cancel"), role: .cancel) {}
        Button(action, role: .destructive) { Task { await apply() } }.disabled(text != zone.name)
      } message: {
        Text(l.t("输入域名以确认\n", "Type the domain to confirm\n") + zone.name)
      }
  }
  private func records(_ name: String, _ rows: [JSON]) -> some View {
    Section(name) {
      ForEach(rows, id: \.self) { row in
        VStack(alignment: .leading) {
          Text(row["type"].string + " · " + row["name"].string).foregroundStyle(.secondary)
          Text(row["content"].string).font(.callout.monospaced()).textSelection(.enabled)
        }
      }
      if rows.isEmpty { Text("—") }
    }
  }
  private func load() async {
    guard let dns else {
      message = l.t("请为该账户配置 DNS 读取权限", "Configure DNS access for this account.")
      return
    }
    busy = true
    defer { busy = false }
    snapshot = nil
    do {
      snapshot = try await MailDNS.preview(zone: zone, mail: mail, dns: dns)
      message = ""
      submitted = false
    } catch { message = error.localizedDescription }
  }
  private func apply() async {
    guard let snapshot, let dns, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      try await snapshot.apply(zone: zone, mail: mail, dns: dns, confirmation: text)
      submitted = true
      message = l.t("变更已提交，请刷新核对生效状态", "Change submitted. Refresh to check its status.")
      await refresh()
    } catch { message = error.localizedDescription }
  }
}
