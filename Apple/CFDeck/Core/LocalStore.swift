import CryptoKit
import Darwin
import Foundation

struct Seed: Codable, Equatable {
  let accountID: String
  let token: String
  var name: String?
  var allowWrites: Bool?
  var proxy: String?

  func account() throws -> Account {
    let label = name?.trimmed ?? ""
    let item = Account(
      label: label.isEmpty ? "Cloudflare" : label,
      accountID: accountID.trimmed.lowercased(),
      tokens: [Token(secret: token.trimmed, writes: allowWrites ?? false)], proxy: proxy ?? "")
    try item.validate()
    return item
  }
}

struct LocalStore {
  let directory: URL
  private let fm = FileManager.default
  private var keyURL: URL { directory.appendingPathComponent("device.key") }
  private var dataURL: URL { directory.appendingPathComponent("accounts.enc") }
  var configURL: URL { directory.appendingPathComponent("config.json") }

  static func standard(_ testing: Bool) throws -> Self {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return Self(
      directory: folder.appendingPathComponent(
        testing ? "CFDeckUITests" : "CFDeck", isDirectory: true))
  }

  static func externalConfig() -> URL? {
    #if targetEnvironment(macCatalyst) || os(macOS)
      guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
      return URL(fileURLWithPath: String(cString: home), isDirectory: true).appendingPathComponent(
        ".config/cfdeck/config.json")
    #else
      return nil
    #endif
  }

  private func read(_ file: URL, privateFile: Bool) throws -> Data {
    let attrs = try fm.attributesOfItem(atPath: file.path)
    guard attrs[.type] as? FileAttributeType == .typeRegular,
      (attrs[.size] as? NSNumber)?.intValue ?? Int.max < 4_194_304,
      !privateFile
        || ((attrs[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid()
          && ((attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o777) & 0o077 == 0)
    else { throw DeckError("配置文件权限或大小异常，请检查文件", "Check the file size, owner and permissions.") }
    return try Data(contentsOf: file)
  }

  private func write(_ bytes: Data, to target: URL) throws {
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    var privateDirectory = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try privateDirectory.setResourceValues(values)
    let temporary = directory.appendingPathComponent(UUID().uuidString)
    guard
      fm.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else {
      throw DeckError("无法创建本地配置文件", "Could not create local configuration")
    }
    defer { if fm.fileExists(atPath: temporary.path) { try? fm.removeItem(at: temporary) } }
    let handle = try FileHandle(forWritingTo: temporary)
    try handle.write(contentsOf: bytes)
    try handle.synchronize()
    try handle.close()
    #if os(iOS) && !targetEnvironment(macCatalyst)
      try fm.setAttributes(
        [.protectionKey: FileProtectionType.complete], ofItemAtPath: temporary.path)
    #endif
    if target == keyURL {
      try fm.moveItem(at: temporary, to: target)
    } else if rename(temporary.path, target.path) != 0 {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  private func key(create: Bool) throws -> SymmetricKey {
    if !fm.fileExists(atPath: keyURL.path) && create && !fm.fileExists(atPath: dataURL.path) {
      let value = SymmetricKey(size: .bits256)
      try write(value.withUnsafeBytes { Data($0) }, to: keyURL)
    }
    let data = try read(keyURL, privateFile: true)
    guard data.count == 32 else { throw DeckError.unexpected }
    return SymmetricKey(data: data)
  }

  func save(_ workspace: Workspace) throws {
    let bytes = try JSONEncoder().encode(workspace)
    guard bytes.count < 4_000_000 else { throw DeckError("配置过大", "Configuration too large") }
    let box = try AES.GCM.seal(bytes, using: key(create: true))
    guard let combined = box.combined else { throw DeckError.unexpected }
    try write(combined, to: dataURL)
  }

  func load() throws -> Workspace {
    guard fm.fileExists(atPath: dataURL.path) else { return Workspace() }
    do {
      let box = try AES.GCM.SealedBox(combined: read(dataURL, privateFile: true))
      let data = try AES.GCM.open(box, using: key(create: false))
      return try JSONDecoder().decode(Workspace.self, from: data)
    } catch {
      throw DeckError(
        "无法读取本地账户，请检查配置目录中的 accounts.enc 和 device.key",
        "Could not open saved accounts. Check accounts.enc and device.key.")
    }
  }

  func seed(environment: [String: String], external: URL?) throws -> Seed? {
    if let account = environment["CF_ACCOUNT_ID"], let token = environment["CF_API_TOKEN"],
      !account.trimmed.isEmpty, !token.trimmed.isEmpty
    {
      return Seed(
        accountID: account, token: token, name: environment["CF_ACCOUNT_NAME"],
        allowWrites: environment["CF_ALLOW_WRITES"] == "1")
    }
    for url in [external, configURL].compactMap({ $0 }) where fm.fileExists(atPath: url.path) {
      return try importSeed(url)
    }
    return nil
  }

  func importSeed(_ file: URL) throws -> Seed {
    let data = try read(file, privateFile: false)
    if let seed = try? JSONDecoder().decode(Seed.self, from: data) { return seed }
    if let fields = try? JSONDecoder().decode([String: String].self, from: data),
      let id = fields["CF_ACCOUNT_ID"], let token = fields["CF_API_TOKEN"]
    {
      return Seed(
        accountID: id, token: token, name: fields["CF_ACCOUNT_NAME"],
        allowWrites: fields["CF_ALLOW_WRITES"] == "1")
    }
    throw DeckError(
      "配置文件需要 accountID 和 token 字段", "Configuration requires accountID and token fields")
  }

  // 外部配置未改变时沿用应用内编辑，避免每次启动覆盖手动改名、删除或权限收窄。
  func applying(_ seed: Seed, to previous: Workspace, explicit: Bool = false) throws -> Workspace {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let fingerprint = Data(SHA256.hash(data: try encoder.encode(seed))).base64EncodedString()
    if !explicit && previous.importedFrom == fingerprint { return previous }
    var next = previous
    var account = try seed.account()
    if let index = next.accounts.firstIndex(where: { $0.accountID == account.accountID }) {
      let old = next.accounts[index]
      account.id = old.id
      if seed.name == nil { account.label = old.label }
      if seed.proxy == nil { account.proxy = old.proxy }
      account.connections = old.connections
      if var token = old.tokens.first(where: \.isDefault) {
        token.secret = seed.token.trimmed
        token.writes = seed.allowWrites ?? false
        account.tokens = [token]
      }
      account.tokens += old.tokens.filter { !$0.isDefault }
      next.accounts[index] = account
    } else {
      next.accounts.append(account)
    }
    next.selected = account.id
    if !explicit { next.importedFrom = fingerprint }
    try save(next)
    return next
  }
}
