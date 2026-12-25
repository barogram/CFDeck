#if targetEnvironment(macCatalyst) || os(macOS)
  import Darwin
  import Foundation

  enum MacInstaller {
    static let identifier = "io.github.barogram.cfdeck.apple"
    static let folder = SoftwareUpdate.folder
    private static let fm = FileManager.default
    private static let permission = DeckError("请把 CFDeck 移到可写的「应用程序」文件夹，或手动安装 DMG",
      "Move CFDeck to a writable Applications folder or install the DMG manually.")

    static func installPending() async throws {
      guard let (update, disk) = try SoftwareUpdate.ready(in: folder) else { return }
      let target = Bundle.main.bundleURL
      let allowed = ["/Applications/CFDeck.app", NSHomeDirectory() + "/Applications/CFDeck.app"]
      guard allowed.contains(target.path) else { throw permission }
      let base = URL.applicationSupportDirectory.appendingPathComponent("CFDeck Backups", isDirectory: true)
      try fm.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      // 外置主目录与应用可能分属不同卷，交换必须在同一个卷上完成。
      let onSameVolume = try fm.attributesOfItem(atPath: base.path)[.systemNumber] as? NSNumber
        == fm.attributesOfItem(atPath: target.path)[.systemNumber] as? NSNumber
      let backups = onSameVolume ? base : target.deletingLastPathComponent().appendingPathComponent(".CFDeck Backups")
      let backup = try stage(disk: disk, update: update, backups: backups)
      do {
        try Task.checkCancellation()
        try swap(staged: backup, target: target, current: SoftwareUpdate.current)
      } catch {
        try? fm.removeItem(at: backup.deletingLastPathComponent())
        throw error
      }
      // 新进程看到的已安装版本与清单相同，不会重复执行更新。
      do {
        try run("/usr/bin/open", ["-n", target.path])
      } catch {
        if renamex_np(backup.path, target.path, UInt32(RENAME_SWAP)) != 0 {
          throw DeckError("无法重新打开，请在访达打开 CFDeck。旧版本已保留。", "Open CFDeck in Finder. The previous version was backed up.")
        }
        throw error
      }
      try? fm.removeItem(at: folder.appendingPathComponent("pending.json"))
      try? fm.removeItem(at: disk)
      exit(0)
    }

    static func swap(staged: URL, target: URL, current: String) throws {
      guard target.standardizedFileURL.path == target.resolvingSymlinksInPath().path,
        target.lastPathComponent == "CFDeck.app", try version(of: target) == current else { throw permission }
      guard renamex_np(staged.path, target.path, UInt32(RENAME_SWAP)) == 0 else { throw permission }
    }

    private static func version(of app: URL) throws -> String {
      let info = try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      guard info.isDirectory == true, info.isSymbolicLink != true,
        let plist = try PropertyListSerialization.propertyList(
          from: Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any],
        plist["CFBundleIdentifier"] as? String == identifier,
        plist["CFBundleExecutable"] as? String == "CFDeck",
        plist["CFBundleSupportedPlatforms"] as? [String] == ["MacOSX"],
        let value = plist["CFBundleShortVersionString"] as? String else { throw SoftwareUpdate.invalid }
      return value
    }

    static func stage(disk: URL, update: SoftwareUpdate, backups: URL) throws -> URL {
      let mount = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try fm.createDirectory(at: mount, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      // 仅清理空的挂载点，卸载失败时绝不递归删除挂载内容。
      defer { _ = rmdir(mount.path) }
      try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, disk.path])
      var mounted = true
      defer { if mounted { try? run("/usr/bin/hdiutil", ["detach", mount.path]) } }
      let source = mount.appendingPathComponent("CFDeck.app")
      guard try version(of: source) == update.version else { throw SoftwareUpdate.invalid }
      let staging = backups.appendingPathComponent("update-" + UUID().uuidString, isDirectory: true)
      try fm.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let app = staging.appendingPathComponent("CFDeck.app")
      do {
        try run("/usr/bin/ditto", [source.path, app.path])
        try run("/usr/bin/hdiutil", ["detach", mount.path])
        mounted = false
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        let binary = try FileHandle(forReadingFrom: app.appendingPathComponent("Contents/MacOS/CFDeck"))
        defer { try? binary.close() }
        // 正式构建只分发小端 Mach-O 64 位 arm64 单一架构。
        guard try binary.read(upToCount: 8) == Data([0xcf,0xfa,0xed,0xfe,0x0c,0,0,1]),
          try version(of: app) == update.version else { throw SoftwareUpdate.invalid }
        return app
      } catch {
        try? fm.removeItem(at: staging)
        throw error
      }
    }

    // Catalyst 没有 Foundation.Process。只运行系统工具，参数不经 shell，不继承业务凭证。
    private static func run(_ executable: String, _ arguments: [String]) throws {
      let environment: [String] = ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=" + NSHomeDirectory()]
      func pointers(_ values: [String]) -> [UnsafeMutablePointer<CChar>?] {
        values.map { value in value.withCString { strdup($0) } } + [nil]
      }
      var argv = pointers([executable] + arguments)
      var env = pointers(environment)
      defer { for p in argv + env { free(p) } }
      var pid: pid_t = 0
      guard posix_spawn(&pid, executable, nil, nil, &argv, &env) == 0 else { throw permission }
      var status: Int32 = 0
      let deadline = ProcessInfo.processInfo.systemUptime + 45
      while true {
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid { break }
        if result == -1 && errno != EINTR { throw permission }
        if ProcessInfo.processInfo.systemUptime > deadline {
          kill(pid, SIGKILL)
          while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
          throw DeckError("安装超时，请重试或手动安装", "Installation timed out. Retry or install manually.")
        }
        usleep(50_000)
      }
      guard status == 0 else {
        let tool = URL(fileURLWithPath: executable).lastPathComponent
        throw DeckError("更新失败（\(tool)），请重试或手动安装", "Update failed (\(tool)). Retry or install manually.")
      }
    }
  }
#endif
