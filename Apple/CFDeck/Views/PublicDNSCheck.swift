import SwiftUI

struct PublicDNSCheck: View {
  let proxy: String
  @State private var owner: String
  @State private var kind: String
  @State private var result: PublicDNS?
  @State private var error: String?
  @State private var checked: Date?
  @State private var lookup: UUID?
  @Environment(\.locale) private var l
  @Environment(\.dismiss) private var dismiss

  init(name: String, type: String, proxy: String) {
    self.proxy = proxy
    _owner = State(initialValue: name)
    _kind = State(initialValue: PublicDNS.types[type] != nil ? type : "A")
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(l.t("完整域名", "Hostname"), text: $owner)
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .disabled(lookup != nil)
          Picker(l.t("记录类型", "Type"), selection: $kind) {
            ForEach(DNSRules.types, id: \.self) { Text($0).tag($0) }
          }.disabled(lookup != nil)
          if owner.contains("*") {
            Text(l.t("请将 * 换成具体的子域名", "Replace * with a specific hostname"))
              .font(.footnote).foregroundStyle(.secondary)
          }
          if lookup == nil {
            Button(l.t("查询公开解析", "Check public DNS")) { lookup = UUID() }
              .disabled(owner.trimmed.isEmpty || owner.contains("*")).accessibilityIdentifier(
                "runLookup")
          } else {
            HStack {
              ProgressView()
              Button(l.t("取消查询", "Cancel lookup")) { lookup = nil }
            }
          }
        } footer: {
          Text(
            l.t(
              "仅向 Cloudflare 1.1.1.1 查询域名，不访问目标网站。",
              "Queries Cloudflare 1.1.1.1 without connecting to the website."))
        }
        if let error { Text(error).foregroundStyle(.red) }
        if let result {
          Section {
            Label(
              status(result),
              systemImage: result.hasAnswer(for: kind)
                ? "checkmark.circle.fill" : "info.circle"
            )
            .foregroundStyle(result.hasAnswer(for: kind) ? Color.green : .primary)
            if let checked {
              LabeledContent(l.t("查询时间", "Checked")) { Text(checked, style: .time) }
            }
            if let answers = result.Answer, !answers.isEmpty {
              LabeledContent(l.t("应答记录", "Answers"), value: answers.count.formatted())
            }
            if result.AD == true {
              Label(l.t("DNSSEC 已验证", "DNSSEC validated"), systemImage: "checkmark.shield")
            }
            ForEach(Array((result.Answer ?? []).enumerated()), id: \.offset) { _, answer in
              VStack(alignment: .leading, spacing: 6) {
                Text("\(answer.label) · \(answer.name) · TTL \(answer.TTL)").font(.caption)
                  .foregroundStyle(.secondary)
                Text(answer.data).font(.callout.monospaced()).textSelection(.enabled)
              }
            }
          } footer: {
            if ["A", "AAAA", "CNAME"].contains(kind) {
              Text(
                l.t(
                  "开启代理或 CNAME 扁平化后，公开结果可能与配置值不同。",
                  "Proxying or CNAME flattening can change the public response."))
            }
          }
        }
      }
      .navigationTitle(l.t("检查公开解析", "Public DNS check")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button(l.t("完成", "Done")) { dismiss() } }
      }
      .onChange(of: owner) {
        result = nil
        error = nil
      }
      .onChange(of: kind) {
        result = nil
        error = nil
      }
      .task(id: lookup) {
        guard let id = lookup else { return }
        result = nil
        error = nil
        defer { if lookup == id { lookup = nil } }
        do {
          let answer = try await PublicDNS.lookup(name: owner, type: kind, proxy: proxy)
          guard !Task.isCancelled, id == lookup else { return }
          result = answer
          checked = Date()
        } catch {
          if !Task.isCancelled && id == lookup { self.error = error.localizedDescription }
        }
      }
    }
  }

  private func status(_ result: PublicDNS) -> String {
    switch result.Status {
    case 0:
      return result.hasAnswer(for: kind)
        ? l.t("已返回 \(kind) 记录", "\(kind) record found")
        : l.t("未返回 \(kind) 记录", "No \(kind) answer")
    case 2: return l.t("解析失败 · SERVFAIL", "Resolver failure · SERVFAIL")
    case 3: return l.t("域名不存在 · NXDOMAIN", "Name does not exist · NXDOMAIN")
    case 5: return l.t("查询被拒绝 · REFUSED", "Query refused · REFUSED")
    default: return l.t("解析响应码", "DNS response code") + " \(result.Status)"
    }
  }
}
