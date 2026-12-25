import SwiftUI
import UIKit

struct OriginCertificateView: View {
  let api: API
  let zone: Zone
  let refresh: () async -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @State private var csr = ""
  @State private var names = ""
  @State private var type = OriginCertificateDraft.KeyType.rsa
  @State private var validity = 365
  @State private var confirming = false
  @State private var busy = false
  @State private var error: String?
  @State private var issued: IssuedOriginCertificate?
  @State private var copied = false
  private func t(_ zh: String, _ en: String) -> String {
    locale.language.languageCode?.identifier == "en" ? en : zh
  }
  private var draft: OriginCertificateDraft {
    OriginCertificateDraft(
      csr: csr,
      hostnames: names.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init),
      keyType: type, validity: validity)
  }
  var body: some View {
    NavigationStack {
      Form {
        if let issued {
          Section {
            Label(t("证书已签发", "Certificate issued"), systemImage: "checkmark.seal")
            if !issued.expiresOn.isEmpty {
              LabeledContent(t("到期时间", "Expires"), value: issued.expiresOn)
            }
            Text(issued.certificate).font(.caption.monospaced()).textSelection(.enabled)
            Button(
              copied ? t("已复制", "Copied") : t("复制证书 PEM", "Copy certificate PEM"),
              systemImage: "doc.on.doc"
            ) {
              UIPasteboard.general.string = issued.certificate
              copied = true
            }
          }
        } else {
          ReadOnlyNotice(api: api)
          Section {
            TextField(t("每行一个完整域名", "One full hostname per line"), text: $names, axis: .vertical)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
              .accessibilityIdentifier("originHostnames")
            Picker(t("证书类型", "Certificate type"), selection: $type) {
              ForEach(OriginCertificateDraft.KeyType.allCases, id: \.self) {
                Text($0.label).tag($0)
              }
            }
            Picker(t("有效期", "Validity"), selection: $validity) {
              ForEach(OriginCertificateDraft.validities, id: \.self) { days in
                Text(t("\(days) 天", "\(days) days")).tag(days)
              }
            }
          } header: {
            Text(zone.name)
          } footer: {
            Text(
              t(
                "支持当前域名及其子域名，也可填写 *. 前缀",
                "Use this domain or its subdomains, with an optional *. prefix."))
          }
          Section {
            TextEditor(text: $csr).font(.caption.monospaced()).frame(minHeight: 210)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
              .accessibilityIdentifier("originCSR")
          } header: {
            Text("PEM CSR")
          } footer: {
            Text(
              t(
                "在服务器生成 CSR，将私钥留在服务器。Cloudflare 会校验 CSR 后签发证书。源站证书用于 Cloudflare 与源站之间的连接。",
                "Generate the CSR on your server and keep its private key there. Cloudflare validates the CSR before issuance. Origin certificates secure the connection between Cloudflare and your origin."
              ))
          }
          if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
      }
      .navigationTitle(t("申请源站证书", "Create origin certificate"))
      .onAppear { if names.isEmpty { names = zone.name } }
      .interactiveDismissDisabled(busy)
      .overlay { if busy { ProgressView() } }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(issued == nil ? t("取消", "Cancel") : t("完成", "Done")) { dismiss() }.disabled(busy)
        }
        if issued == nil {
          ToolbarItem(placement: .confirmationAction) {
            WriteButton(api: api, title: t("申请…", "Create…"), icon: "checkmark") {
              do {
                _ = try draft.body(zone: zone)
                error = nil
                confirming = true
              } catch { self.error = error.localizedDescription }
            }.disabled(busy || csr.trimmed.isEmpty || names.trimmed.isEmpty)
          }
        }
      }
      .confirmationDialog(
        t("申请源站证书？", "Create origin certificate?"), isPresented: $confirming,
        titleVisibility: .visible
      ) {
        Button(t("确认申请", "Create certificate")) { Task { await create() } }
      } message: {
        Text(names + "\n" + type.label + " · " + t("\(validity) 天", "\(validity) days"))
      }
    }
  }
  private func create() async {
    guard !busy, issued == nil else { return }
    busy = true
    defer { busy = false }
    do {
      issued = try await draft.create(api: api, zone: zone)
      csr = ""
      await refresh()
    } catch { self.error = error.localizedDescription }
  }
}
