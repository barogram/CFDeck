import CryptoKit
import Foundation

struct SyncProfile: Codable, Equatable, Sendable {
  enum Destination: String, Codable, CaseIterable { case folder, webDAV }
  var enabled = false
  var destination: Destination = .folder
  var folder: Data?
  var folderName = ""
  var server = ""
  var user = ""
  var password = ""
  var key = ""
  static let filename = "CFDeck-v1.enc"
  static let limit = 4_000_000
  private static let context = Data("CFDeck/accounts/v1".utf8)

  static func newKey() -> String {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }
  }
  func secret() throws -> SymmetricKey {
    guard let bytes = Data(base64Encoded: key.trimmed), bytes.count == 32 else {
      throw DeckError("请生成或粘贴同步密钥", "Generate or enter a sync key")
    }
    return SymmetricKey(data: bytes)
  }
  func validate() throws {
    guard enabled else { throw DeckError("同步已关闭", "Sync is off") }
    _ = try secret()
    if destination == .folder {
      guard folder != nil else { throw DeckError("请先选择文件夹", "Choose a folder first") }
    } else {
      _ = try webRequest()
    }
  }

  func encrypt(_ accounts: [Account]) throws -> Data {
    for account in accounts { try account.validate() }
    let bytes = try JSONEncoder().encode(accounts.map(\.portable))
    guard bytes.count < Self.limit - 32 else { throw DeckError("同步数据过大", "Sync data is too large") }
    let box = try AES.GCM.seal(bytes, using: secret(), authenticating: Self.context)
    guard let combined = box.combined else { throw DeckError.unexpected }
    return combined
  }
  func decrypt(_ data: Data) throws -> [Account] {
    guard data.count < Self.limit else { throw DeckError.unexpected }
    let secret = try secret()
    do {
      let clear = try AES.GCM.open(
        AES.GCM.SealedBox(combined: data), using: secret, authenticating: Self.context)
      let accounts = try JSONDecoder().decode([Account].self, from: clear)
      for account in accounts {
        try account.validate()
        guard Set(account.tokens.map(\.id)).count == account.tokens.count else {
          throw DeckError.conflict
        }
      }
      return accounts.map(\.portable)
    } catch {
      throw DeckError(
        "无法解密或验证文件。请核对同步密钥和文件版本。",
        "Could not verify this file. Check the sync key and file version.")
    }
  }

  struct Snapshot: Sendable {
    var bytes: Data?
    var etag: String?
  }
  private static var changed: DeckError {
    DeckError("远端文件已更改，请重新比对", "The remote file changed. Compare again.")
  }

  func read(proxy: String) async throws -> Snapshot {
    try validate()
    if destination == .folder { return try fileOperation() }
    let request = try webRequest()
    let client = URLSession(configuration: try API.configuration(proxy))
    defer { client.finishTasksAndInvalidate() }
    let (bytes, response) = try await client.bytes(for: request, delegate: NoRedirect.shared)
    guard let http = response as? HTTPURLResponse else { throw DeckError.unexpected }
    if http.statusCode == 404 { return Snapshot() }
    guard http.statusCode == 200 else { throw Self.httpError(http.statusCode) }
    guard http.expectedContentLength < Self.limit else { throw DeckError.unexpected }
    var data = Data()
    for try await byte in bytes {
      guard data.count < Self.limit else { throw DeckError.unexpected }
      data.append(byte)
    }
    return Snapshot(bytes: data, etag: http.value(forHTTPHeaderField: "ETag"))
  }

  func write(_ accounts: [Account], replacing original: Snapshot, proxy: String) async throws {
    try validate()
    let encrypted = try encrypt(accounts)
    try Task.checkCancellation()
    if destination == .folder {
      _ = try fileOperation(replacing: original, with: encrypted)
      return
    }
    let request = try webRequest(replacing: original)
    let client = URLSession(configuration: try API.configuration(proxy))
    defer { client.finishTasksAndInvalidate() }
    let (_, result) = try await client.upload(
      for: request, from: encrypted, delegate: NoRedirect.shared)
    guard let http = result as? HTTPURLResponse else { throw DeckError.unexpected }
    guard [200, 201, 204].contains(http.statusCode) else { throw Self.httpError(http.statusCode) }
  }

  private static func httpError(_ status: Int) -> DeckError {
    if status == 412 { return changed }
    return DeckError(
      "WebDAV 返回 HTTP \(status)，请核对文件夹和授权",
      "WebDAV returned HTTP \(status). Check the folder and credentials.")
  }

  func webRequest(replacing original: Snapshot? = nil) throws -> URLRequest {
    guard let url = URL(string: server.trimmed), url.scheme == "https", url.host?.isEmpty == false,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      !user.contains(":"), !user.isEmpty, !password.isEmpty
    else {
      throw DeckError("请填写 HTTPS 文件夹地址、用户名和密码", "Enter an HTTPS folder URL, username and password")
    }
    var request = URLRequest(url: url.appendingPathComponent(Self.filename))
    let basic = Data((user + ":" + password).utf8).base64EncodedString()
    request.setValue("Basic " + basic, forHTTPHeaderField: "Authorization")
    if let original {
      request.httpMethod = "PUT"
      request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
      if original.bytes == nil {
        request.setValue("*", forHTTPHeaderField: "If-None-Match")
      } else {
        guard let etag = original.etag, etag.count > 2, etag.first == "\"", etag.last == "\"",
          !etag.dropFirst().dropLast().contains("\""), !etag.contains(where: \.isNewline)
        else {
          throw DeckError(
            "服务器未提供强 ETag，无法安全更新已有文件",
            "A strong ETag is required to update this WebDAV file.")
        }
        request.setValue(etag, forHTTPHeaderField: "If-Match")
      }
    }
    return request
  }

  private func fileOperation(replacing previous: Snapshot? = nil, with next: Data? = nil) throws
    -> Snapshot
  {
    guard let folder else { throw DeckError.unexpected }
    var stale = false
    let directory = try URL(
      resolvingBookmarkData: folder, options: [.withoutUI], relativeTo: nil,
      bookmarkDataIsStale: &stale)
    guard !stale, directory.isFileURL else {
      throw DeckError("请重新选择同步文件夹", "Choose the sync folder again")
    }
    let scoped = directory.startAccessingSecurityScopedResource()
    defer { if scoped { directory.stopAccessingSecurityScopedResource() } }
    guard try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
      throw DeckError.unexpected
    }
    let target = directory.appendingPathComponent(Self.filename)
    let coordinator = NSFileCoordinator()
    var failure: NSError?
    var result: Result<Snapshot, Error>?
    // 文件提供程序可能在预览后更新本地副本。写入前在同一个协调区间内再次比较。
    func access(_ url: URL) {
      result = Result {
        let fm = FileManager.default
        let data: Data?
        if fm.fileExists(atPath: url.path) {
          let attrs = try fm.attributesOfItem(atPath: url.path)
          guard attrs[.type] as? FileAttributeType == .typeRegular,
            (attrs[.size] as? NSNumber)?.intValue ?? Int.max < Self.limit,
            NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty != false
          else { throw Self.changed }
          data = try Data(contentsOf: url)
        } else {
          data = nil
        }
        if let previous, let next {
          guard data == previous.bytes else { throw Self.changed }
          try next.write(to: url, options: data == nil ? .withoutOverwriting : .atomic)
        }
        return Snapshot(bytes: data)
      }
    }
    if next == nil {
      coordinator.coordinate(
        readingItemAt: target, options: [], error: &failure, byAccessor: access)
    } else {
      coordinator.coordinate(
        writingItemAt: target, options: .forReplacing, error: &failure, byAccessor: access)
    }
    if let failure { throw failure }
    guard let result else { throw DeckError.unexpected }
    return try result.get()
  }
}

extension Account {
  // 设备的代理和写权限不随凭证跨设备传播。
  var portable: Account {
    var copy = self
    copy.accountID = accountID.lowercased()
    copy.proxy = ""
    copy.applicationProxy = nil
    for i in copy.tokens.indices { copy.tokens[i].writes = false }
    for key in connections.keys { copy.connections[key]?.writes = false }
    return copy
  }
}

struct SyncReview: Sendable {
  let snapshot: SyncProfile.Snapshot
  let local: [Account]
  let remote: [Account]
  let upload, download, conflicts: [Account]

  init(profile: SyncProfile, local: [Account], snapshot: SyncProfile.Snapshot) throws {
    let remote = try snapshot.bytes.map(profile.decrypt) ?? []
    for rows in [local, remote] {
      guard Set(rows.map { $0.accountID.lowercased() }).count == rows.count,
        Set(rows.map(\.id)).count == rows.count
      else {
        throw DeckError("有重复的账户，请先检查配置", "Resolve duplicate accounts before syncing")
      }
    }
    self.snapshot = snapshot
    self.local = local
    self.remote = remote
    upload = local.filter { entry in
      !remote.contains { $0.accountID.lowercased() == entry.accountID.lowercased() }
    }
    download = remote.filter { entry in
      !local.contains { $0.accountID.lowercased() == entry.accountID.lowercased() }
    }
    conflicts = local.filter { entry in
      guard
        var other = remote.first(where: {
          $0.accountID.lowercased() == entry.accountID.lowercased()
        })
      else { return false }
      other.id = entry.id
      return other != entry.portable
    }
  }

  func merge(useRemote: [UUID: Bool]) throws -> (accounts: [Account], publish: Bool) {
    guard conflicts.allSatisfy({ useRemote[$0.id] != nil }) else {
      throw DeckError("请选择保留哪一份配置", "Choose which version to keep")
    }
    var accounts = local
    for i in accounts.indices where useRemote[accounts[i].id] == true {
      guard
        var incoming = remote.first(where: { $0.accountID == accounts[i].accountID.lowercased() })
      else {
        throw DeckError.unexpected
      }
      incoming.id = accounts[i].id
      incoming.accountID = accounts[i].accountID
      incoming.proxy = accounts[i].proxy
      accounts[i] = incoming
    }
    accounts += download
    guard Set(accounts.map(\.id)).count == accounts.count else { throw DeckError.conflict }
    return (accounts, !upload.isEmpty || conflicts.contains { useRemote[$0.id] == false })
  }
}
