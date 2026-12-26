import SwiftUI

struct ManagedBucketDomain: View {
  let api: API
  let bucket: String
  @Environment(\.locale) private var l
  @State private var current: JSON?
  @State private var error: String?
  @State private var confirming = false
  @State private var busy = false

  var body: some View {
    Section("r2.dev") {
      if let current, case .bool(let enabled) = current["enabled"] {
        LabeledContent(l.t("公共开发域名", "Public development domain")) {
          Text(current["domain"].string).textSelection(.enabled)
        }
        WriteButton(
          api: api,
          title: enabled
            ? l.t("关闭公开访问…", "Disable public access…") : l.t("开启公开访问…", "Enable public access…"),
          icon: enabled ? "lock" : "lock.open"
        ) { confirming = true }
      }
      if busy { ProgressView() }
      if let error {
        Text(error).foregroundStyle(.red)
        Button(l.t("重试", "Retry")) { Task { await load() } }
      }
    }
    .disabled(busy)
    .task(id: bucket) { await load() }
    .alert(l.t("修改 r2.dev 访问权限？", "Change r2.dev access?"), isPresented: $confirming) {
      Button(l.t("取消", "Cancel"), role: .cancel) {}
      Button(l.t("确认修改", "Confirm change"), role: .destructive) {
        Task { await load(update: true) }
      }
    } message: {
      Text(
        bucket + "\n"
          + (current?["enabled"] == .bool(true)
            ? l.t(
              "此域名的公开链接将失效。自定义域名不受影响。",
              "Public links on this domain will stop working. Custom domains are unaffected.")
            : l.t(
              "所有人均可通过此开发域名读取桶内对象。",
              "Anyone will be able to read objects on this development domain.")))
    }
  }
  @MainActor private func load(update: Bool = false) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let store = ManagedDomain(api: api, bucket: bucket)
      if update {
        guard let result = current else { throw DeckError.conflict }
        current = try await store.toggle(result)
      } else {
        current = try await store.read()
      }
      error = nil
    } catch {
      current = nil
      self.error = error.localizedDescription
    }
  }
}
