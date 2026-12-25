import CryptoKit
import Foundation

struct SoftwareUpdate: Codable, Sendable, Equatable {
  static let repository = "https://github.com/barogram/CFDeck"
  static let folder = URL.cachesDirectory.appendingPathComponent("CFDeckUpdate", isDirectory: true)
  static func shouldCheck(enabled: Bool, lastAttempt: Date?, now: Date = Date()) -> Bool {
    guard enabled else { return false }
    guard let lastAttempt else { return true }
    let elapsed = now.timeIntervalSince(lastAttempt)
    return elapsed >= 86_400 || elapsed < 0
  }

  static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
  static let publicKey = "udqvIHtgBCQG0xRQxQjy9e83dwSxePK9ZWCruqnXV6c="
  static let invalid = DeckError("更新包校验失败，请从 GitHub 重新下载", "Update verification failed. Download again from GitHub.")
  let version: String
  let size: Int
  let digest: String
  var release: URL { URL(string: Self.repository + "/releases/tag/v" + version)! }
  private var asset: URL {
    let base = Self.repository + "/releases/download/v" + version + "/CFDeck-" + version
    #if targetEnvironment(macCatalyst) || os(macOS)
      return URL(string: base + "-macOS-arm64.dmg")!
    #else
      return URL(string: base + "-unsigned.ipa")!
    #endif
  }
  var signedMessage: Data { Data("CFDeck-macOS-arm64 \(version) \(size) \(digest)\n".utf8) }

  private struct Release: Decodable {
    struct Asset: Decodable {
      let name: String
      let size: Int
      let digest: String?
    }
    let tag_name: String
    let prerelease, draft: Bool
    let assets: [Asset]
  }

  static func numbers(_ version: String) throws -> [Int] {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3 else { throw invalid }
    return try parts.map {
      guard let n = Int($0), n >= 0, n <= 999999, String(n) == $0 else { throw invalid }
      return n
    }
  }

  static func parse(_ data: Data, current: String) throws -> Self? {
    let result = try JSONDecoder().decode(Release.self, from: data)
    guard !result.draft, !result.prerelease, result.tag_name.hasPrefix("v") else { throw invalid }
    let next = String(result.tag_name.dropFirst())
    guard try numbers(current).lexicographicallyPrecedes(numbers(next)) else { return nil }
    let name = Self(version: next, size: 0, digest: "").asset.lastPathComponent
    guard let asset = result.assets.first(where: { $0.name == name }),
      (1...128_000_000).contains(asset.size),
      let hash = asset.digest, hash.utf8.count == 71, hash.range(of: #"^sha256:[0-9a-f]{64}$"#, options: .regularExpression) != nil
    else { throw invalid }
    #if targetEnvironment(macCatalyst) || os(macOS)
      guard result.assets.contains(where: { $0.name == name + ".sig" && $0.size == 64 }) else {
        throw DeckError("新版尚未提供更新签名，请稍后再试", "The update signature is not yet available. Try again later.")
      }
    #endif
    return Self(version: next, size: asset.size, digest: String(hash.dropFirst(7)))
  }

  static func client(proxy: String) throws -> URLSession {
    let config = try API.configuration(proxy)
    config.timeoutIntervalForResource = 180
    config.httpAdditionalHeaders = ["User-Agent": "CFDeck-Update"]
    return URLSession(configuration: config)
  }

  static func check(proxy: String) async throws -> Self? {
    let session = try client(proxy: proxy)
    defer { session.finishTasksAndInvalidate() }
    let url = URL(string: "https://api.github.com/repos/barogram/CFDeck/releases/latest")!
    let (data, response) = try await session.data(from: url, delegate: NoRedirect.shared)
    try validateResponse(response)
    return try parse(data, current: current)
  }

  private static func validateResponse(_ response: URLResponse) throws {
    guard let http = response as? HTTPURLResponse else { throw invalid }
    guard http.statusCode == 200 else {
      throw DeckError("GitHub 返回 HTTP \(http.statusCode)，请稍后重试", "GitHub returned HTTP \(http.statusCode). Try later.")
    }
  }

  func verifyFile(_ file: URL) throws {
    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
    guard info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize == size,
      (1...128_000_000).contains(size) else { throw Self.invalid }
    let input = try FileHandle(forReadingFrom: file)
    defer { try? input.close() }
    var hash = SHA256()
    while let part = try input.read(upToCount: 256 * 1024), !part.isEmpty {
      try Task.checkCancellation()
      hash.update(data: part)
    }
    guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest else { throw Self.invalid }
  }

  func verifySignature(_ signature: Data, key: String = publicKey) throws {
    guard let raw = Data(base64Encoded: key),
      let publisher = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
      publisher.isValidSignature(signature, for: signedMessage) else { throw Self.invalid }
  }

  struct Pending: Codable, Sendable {
    let update: SoftwareUpdate
    let signature: Data
  }

  func download(proxy: String, directory: URL) async throws -> URL {
    let session = try Self.client(proxy: proxy)
    defer { session.finishTasksAndInvalidate() }
    #if targetEnvironment(macCatalyst) || os(macOS)
      let (signature, proof) = try await session.data(from: asset.appendingPathExtension("sig"), delegate: UpdateRedirect())
      try Self.validateResponse(proof)
      try verifySignature(signature)
    #endif
    let (temporary, response) = try await session.download(from: asset, delegate: UpdateRedirect())
    defer { try? FileManager.default.removeItem(at: temporary) }
    try Self.validateResponse(response)
    try verifyFile(temporary)
    try Task.checkCancellation()
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let file = directory.appendingPathComponent(asset.lastPathComponent)
    if fm.fileExists(atPath: file.path) {
      _ = try fm.replaceItemAt(file, withItemAt: temporary)
    } else {
      try fm.moveItem(at: temporary, to: file)
    }
    #if targetEnvironment(macCatalyst) || os(macOS)
      let manifest = try JSONEncoder().encode(Pending(update: self, signature: signature))
      try manifest.write(to: directory.appendingPathComponent("pending.json"), options: .atomic)
    #endif
    return file
  }

  static func ready(in directory: URL, installed: String = current) throws -> (Self, URL)? {
    let manifest = directory.appendingPathComponent("pending.json")
    guard FileManager.default.fileExists(atPath: manifest.path) else { return nil }
    let pending = try JSONDecoder().decode(Pending.self, from: Data(contentsOf: manifest))
    let update = pending.update
    try update.verifySignature(pending.signature)
    guard try numbers(installed).lexicographicallyPrecedes(numbers(update.version)) else { return nil }
    let file = directory.appendingPathComponent(update.asset.lastPathComponent)
    try update.verifyFile(file)
    return (update, file)
  }
}

final class UpdateRedirect: NSObject, URLSessionTaskDelegate, Sendable {
  static func allowed(_ url: URL) -> Bool {
    url.scheme == "https" && url.port == nil && url.user == nil && url.password == nil
      && ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
  }
  func urlSession(_ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void) {
    guard let url = request.url, Self.allowed(url) else { completionHandler(nil); return }
    // GitHub 下载重定向只保留目标地址，绝不转发业务请求头。
    completionHandler(URLRequest(url: url))
  }
}
