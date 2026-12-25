import SwiftUI
import UniformTypeIdentifiers

struct SyncSettings: View {
  @Environment(Session.self) private var session
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var l
  @State private var draft: SyncProfile
  @State private var picking = false
  @State private var review: SyncReview?
  @State private var choices = [UUID: Bool]()
  @State private var busy = false
  @State private var error: String?
  @State private var copied = false
  private var proxy: String {
    let settings = session.workspace.appProxy
    return settings?.enabled == true ? settings?.address ?? "" : ""
  }

  init(profile: SyncProfile?) {
    _draft = State(initialValue: profile ?? SyncProfile())
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(l.t("启用手动同步", "Enable manual sync"), isOn: $draft.enabled)
            .accessibilityIdentifier("enableSync")
        } footer: {
          Text(
            l.t(
              "默认只保存在本机。同步包含账户和凭据，不包含代理或写权限。新导入的配置默认只读。",
              "Local by default. Sync includes accounts and credentials. Proxies stay local and imported credentials are read-only."
            ))
        }
        if draft.enabled {
          destination
          Section {
            SecureField(l.t("同步密钥", "Sync key"), text: $draft.key).textContentType(.none)
            if draft.key.isEmpty {
              Button(l.t("生成同步密钥", "Generate sync key")) { draft.key = SyncProfile.newKey() }
                .accessibilityIdentifier("generateSyncKey")
            } else {
              Button(
                copied
                  ? l.t("已复制，60 秒后过期", "Copied for 60 seconds") : l.t("复制同步密钥", "Copy sync key")
              ) {
                UIPasteboard.general.setItems(
                  [[UTType.utf8PlainText.identifier: draft.key.trimmed]],
                  options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
                copied = true
              }
            }
          } footer: {
            Text(
              l.t(
                "首台设备生成密钥并单独保管。其他设备粘贴同一密钥。密钥不会上传，遗失后无法从云端恢复。",
                "Generate the key on the first device and keep a separate copy. Paste it on other devices. The key is never uploaded and cannot be recovered from the cloud."
              ))
          }
          if let review {
            comparison(review)
          } else {
            Button(l.t("比对本机与远端", "Compare with remote")) { Task { await compare() } }
              .accessibilityIdentifier("compareSync")
          }
        }
        if busy { ProgressView() }
        if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
      }
      .disabled(busy)
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .onChange(of: draft) {
        review = nil
        error = nil
        copied = false
      }
      .navigationTitle(l.t("配置同步", "Account sync")).navigationBarTitleDisplayMode(.inline)
      .interactiveDismissDisabled(busy)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(l.t("取消", "Cancel")) { dismiss() }.disabled(busy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(l.t("保存设置", "Save settings")) {
            do {
              if draft.enabled {
                try draft.validate()
                if let old = session.workspace.syncProfile, old.key.trimmed != draft.key.trimmed,
                  review?.snapshot.bytes == nil
                {
                  throw DeckError(
                    "请先用新密钥比对已有的同步文件", "Verify the new key against a saved sync file first")
                }
                try session.persist { $0.syncProfile = draft }
              } else {
                try session.persist { $0.syncProfile?.enabled = false }
              }
              dismiss()
            } catch { self.error = error.localizedDescription }
          }.disabled(busy)
        }
      }
    }
  }

  private var destination: some View {
    Section {
      Picker(l.t("同步位置", "Destination"), selection: $draft.destination) {
        Text("iCloud Drive").tag(SyncProfile.Destination.folder)
        Text("WebDAV").tag(SyncProfile.Destination.webDAV)
      }.pickerStyle(.segmented)
      if draft.destination == .folder {
        Button(
          draft.folderName.isEmpty ? l.t("选择文件夹…", "Choose folder…") : draft.folderName,
          systemImage: "folder"
        ) { picking = true }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
          do {
            let folder = try result.get()
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            draft.folder = try folder.bookmarkData(
              options: .minimalBookmark,
              includingResourceValuesForKeys: nil, relativeTo: nil)
            draft.folderName = folder.lastPathComponent
          } catch { self.error = error.localizedDescription }
        }
      } else {
        TextField(l.t("HTTPS 文件夹地址", "HTTPS folder URL"), text: $draft.server).keyboardType(.URL)
          .onChange(of: draft.server) { draft.password = "" }
        TextField(l.t("用户名", "Username"), text: $draft.user)
        SecureField(l.t("应用专用密码", "App password"), text: $draft.password)
      }
    } footer: {
      Text(
        draft.destination == .folder
          ? l.t(
            "在各设备上选同一个 iCloud Drive 文件夹。选择本地目录只会保存到本机。",
            "Choose the same iCloud Drive folder on each device. A local folder stays on this device."
          )
          : l.t(
            "使用已存在的文件夹。更新文件要求服务器支持强 ETag。",
            "Use an existing folder. Updates require strong ETags."))
    }
  }

  private func comparison(_ review: SyncReview) -> some View {
    Section {
      ForEach(review.upload) { account in
        Label(account.label, systemImage: "arrow.up.circle").accessibilityHint(l.t("上传", "Upload"))
      }
      ForEach(review.download) { account in
        Label(account.label, systemImage: "arrow.down.circle").accessibilityHint(
          l.t("导入", "Import"))
      }
      ForEach(review.conflicts) { account in
        VStack(alignment: .leading) {
          Text(account.label + " · …" + account.accountID.suffix(6))
          Picker(
            l.t("以此为准", "Keep"),
            selection: Binding(
              get: { choices[account.id] }, set: { choices[account.id] = $0 }
            )
          ) {
            Text(l.t("保留本机", "Keep local")).tag(false as Bool?)
            Text(l.t("使用远端", "Use remote")).tag(true as Bool?)
          }.pickerStyle(.segmented)
        }
      }
      if review.conflicts.isEmpty && review.upload.isEmpty && review.download.isEmpty {
        Text(l.t("无需同步", "Up to date"))
      } else {
        Button(l.t("确认合并并同步", "Merge and sync")) { Task { await merge(review) } }
          .disabled(choices.count != review.conflicts.count)
      }
    } header: {
      Text(
        l.t(
          "上传 \(review.upload.count) · 导入 \(review.download.count) · 冲突 \(review.conflicts.count)",
          "Upload \(review.upload.count) · Import \(review.download.count) · Conflicts \(review.conflicts.count)"
        ))
    } footer: {
      Text(
        l.t(
          "使用远端配置会关闭该账户在本机的写权限。单侧移除不会同步删除，另一侧的账户会重新合并。",
          "Using a remote account turns off its local write permissions. Removing an account on one side does not delete it on the other."
        ))
    }
  }

  private func compare() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    choices = [:]
    error = nil
    do {
      let snapshot = try await draft.read(proxy: proxy)
      if let old = session.workspace.syncProfile, old.key.trimmed != draft.key.trimmed,
        snapshot.bytes == nil
      {
        throw DeckError(
          "新位置没有可验证的文件，请使用原同步密钥", "Use the original key when syncing to an empty folder")
      }
      review = try SyncReview(profile: draft, local: session.workspace.accounts, snapshot: snapshot)
    } catch { self.error = error.localizedDescription }
  }

  private func merge(_ plan: SyncReview) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let merged = try plan.merge(useRemote: choices)
      guard session.workspace.accounts == plan.local else { throw DeckError.conflict }
      // 保存本机密钥成功后才允许创建远端文件。
      try session.persist { $0.syncProfile = draft }
      if !merged.publish {
        let current = try await draft.read(proxy: proxy)
        guard current.bytes == plan.snapshot.bytes else { throw DeckError.conflict }
      } else {
        try await draft.write(merged.accounts, replacing: plan.snapshot, proxy: proxy)
      }
      guard session.workspace.accounts == plan.local else { throw DeckError.conflict }
      if merged.accounts != plan.local { try session.persist { $0.accounts = merged.accounts } }
      dismiss()
    } catch {
      review = nil
      self.error = error.localizedDescription
    }
  }
}
