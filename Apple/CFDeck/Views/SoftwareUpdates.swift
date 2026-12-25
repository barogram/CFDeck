import SwiftUI

@Observable @MainActor final class UpdateManager {
  enum Phase { case idle, checking, downloading, installing }
  private let defaults = UserDefaults.standard
  private let attemptKey = "updates.lastAttempt"
  private(set) var lastSuccess = UserDefaults.standard.object(forKey: "updates.lastSuccess") as? Date
  private(set) var phase: Phase = .idle
  private(set) var available: SoftwareUpdate?
  private(set) var package: URL?
  private(set) var error: String?
  private(set) var upToDate = false
  private var enabled: Bool { defaults.bool(forKey: "updates.enabled") }

  func check(proxy: String, automatic: Bool = false) async {
    guard phase == .idle else { return }
    if automatic {
      guard package == nil, SoftwareUpdate.shouldCheck(enabled: enabled,
        lastAttempt: defaults.object(forKey: attemptKey) as? Date) else { return }
    }
    defaults.set(Date(), forKey: attemptKey)
    phase = .checking
    error = nil
    upToDate = false
    do {
      let latest = try await SoftwareUpdate.check(proxy: proxy)
      if latest != available { package = nil }
      available = latest
      upToDate = latest == nil
      lastSuccess = Date()
      defaults.set(lastSuccess, forKey: "updates.lastSuccess")
    } catch { self.error = error.localizedDescription }
    phase = .idle
    #if targetEnvironment(macCatalyst)
      if enabled && error == nil && available != nil && package == nil { await download(proxy: proxy) }
    #endif
  }

  func download(proxy: String) async {
    guard let available, phase == .idle else { return }
    phase = .downloading
    error = nil
    defer { phase = .idle }
    do {
      package = try await available.download(proxy: proxy, directory: SoftwareUpdate.folder)
    } catch { self.error = error.localizedDescription }
  }

  #if targetEnvironment(macCatalyst)
    func install(atLaunch: Bool = false) async {
      guard phase == .idle, !atLaunch || enabled else { return }
      guard FileManager.default.fileExists(atPath: SoftwareUpdate.folder.appendingPathComponent("pending.json").path)
      else {
        if !atLaunch { package = nil; error = SoftwareUpdate.invalid.localizedDescription }
        return
      }
      phase = .installing
      defer { phase = .idle }
      do {
        try await MacInstaller.installPending()
      } catch {
        self.error = error.localizedDescription
        package = nil
        // 出错后不让损坏的缓存或不可写路径反复阻塞启动。
        try? FileManager.default.removeItem(at: SoftwareUpdate.folder.appendingPathComponent("pending.json"))
      }
    }
  #endif
}

struct UpdateSettings: View {
  @Environment(Session.self) private var session
  @Environment(\.locale) private var l
  @AppStorage("updates.enabled") private var enabled = false
  @State private var confirming = false
  private var updates: UpdateManager { session.updates }

  var body: some View {
    Section {
      LabeledContent(l.t("当前版本", "Installed version"), value: SoftwareUpdate.current)
      Toggle(l.t("自动检查更新", "Check for updates automatically"), isOn: $enabled)
        .accessibilityIdentifier("autoUpdates")
        .disabled(updates.phase == .installing)
        .onChange(of: enabled) {
          if enabled && !session.testing { Task { await updates.check(proxy: session.updateProxy, automatic: true) } }
        }
      if let version = updates.available {
        Link(l.t("查看 v\(version.version) 更新内容", "What’s new in v\(version.version)"), destination: version.release)
      }
      if updates.phase != .idle {
        HStack {
          ProgressView().controlSize(.small)
          switch updates.phase {
          case .checking: Text(l.t("正在检查更新…", "Checking for updates…"))
          case .downloading: Text(l.t("正在下载并校验…", "Downloading and verifying…"))
          case .installing: Text(l.t("正在安装…", "Installing…"))
          case .idle: EmptyView()
          }
        }
      } else {
        if updates.package != nil {
          #if targetEnvironment(macCatalyst)
            Button(l.t("安装并重新打开…", "Install and reopen…")) { confirming = true }
              .confirmationDialog(l.t("保存好正在编辑的内容后再安装", "Save your work before installing"),
                isPresented: $confirming, titleVisibility: .visible) {
                Button(l.t("安装并重新打开", "Install and reopen")) { Task { await updates.install() } }
              }
          #else
            if let file = updates.package {
              ShareLink(item: file) { Label(l.t("保存 IPA…", "Save IPA…"), systemImage: "square.and.arrow.up") }
            }
          #endif
        } else if updates.available != nil {
          Button(l.t("下载更新", "Download update")) {
            Task { await updates.download(proxy: session.updateProxy) }
          }
        }
        Button(l.t("立即检查", "Check now")) {
          Task { await updates.check(proxy: session.updateProxy) }
        }.accessibilityIdentifier("checkUpdates")
      }
      if let error = updates.error {
        Text(error).foregroundStyle(.red).font(.callout)
        Link(l.t("在 GitHub 查看最新版本", "View latest release on GitHub"),
          destination: URL(string: SoftwareUpdate.repository + "/releases/latest")!)
      } else if updates.upToDate {
        Label(l.t("已是最新版本", "Up to date"), systemImage: "checkmark.circle").foregroundStyle(.secondary)
      }
      if let date = updates.lastSuccess {
        LabeledContent(l.t("上次检查", "Last checked")) {
          Text(date, format: .dateTime.month().day().hour().minute())
        }.font(.footnote).foregroundStyle(.secondary)
      }
    } header: {
      Label(l.t("软件更新", "Software Update"), systemImage: "arrow.triangle.2.circlepath")
    } footer: {
      #if targetEnvironment(macCatalyst)
        Text(l.t("开启后，使用时每 24 小时向 GitHub 检查一次。新版会自动下载，下次启动时安装并保留旧版。",
          "While in use, check GitHub every 24 hours. Updates download automatically and install at next launch with a backup."))
      #else
        Text(l.t("开启后，使用时每 24 小时向 GitHub 检查一次。下载的 IPA 需要自行签名后安装。",
          "While in use, check GitHub every 24 hours. Sign the downloaded IPA before installing it."))
      #endif
    }
  }
}
