import CryptoKit
import Foundation

struct ObjectCredentials: Sendable {
  let accountID: String
  let accessKey: String
  let secretKey: String
  let publicOrigin: String
  private let initialWrites: Bool
  let permission: WriteAccess?
  var allowWrites: Bool { permission?.enabled ?? initialWrites }
  var proxy: String

  init(
    accountID: String, accessKey: String, secretKey: String, publicOrigin: String,
    allowWrites: Bool,
    proxy: String = "", permission: WriteAccess? = nil
  ) {
    self.accountID = accountID
    self.accessKey = accessKey
    self.secretKey = secretKey
    self.publicOrigin = publicOrigin
    self.initialWrites = allowWrites
    self.proxy = proxy
    self.permission = permission
  }
}
struct R2Object: Identifiable, Sendable {
  let key: String
  let size: Int64
  let modified: String
  let etag: String
  var id: String { key }
}
struct R2Page: Sendable {
  let objects: [R2Object]
  let folders: [String]
  let next: String?
}
struct R2Failure: LocalizedError {
  let message: String
  var status: Int? = nil
  var english: String? = nil
  var errorDescription: String? {
    if UserDefaults.standard.string(forKey: "language") == "en" {
      return english ?? Self.translations[message] ?? message
    }
    return message
  }
  private static let translations = [
    "R2 返回了无法读取的数据": "R2 returned unreadable data",
    "请检查 R2 账户 ID 和存储桶名称": "Check the R2 account ID and bucket name",
    "对象名称无效": "Invalid object key",
    "R2 地址无效": "Invalid R2 URL",
    "请先在账户设置中允许修改": "Enable changes in account settings",
    "R2 没有返回 HTTP 响应": "R2 did not return an HTTP response",
    "下载失败，请检查权限与对象名称": "Download failed. Check permissions and the object key",
    "对象名称已存在，请换一个名称": "The object key already exists. Choose another name",
    "R2 未完成复制，请刷新后重试": "R2 did not confirm the copy. Refresh before retrying",
    "R2 没有返回分片上传 ID": "R2 did not return a multipart upload ID",
    "文件超过分片上传限制": "The file exceeds the multipart upload limit",
    "上传分片缺少 ETag": "The uploaded part has no ETag",
    "R2 未确认分片上传完成，请刷新列表": "R2 did not confirm completion. Refresh the object list",
    "上传失败且未能清理未完成分片，请在 R2 控制台检查":
      "Upload failed and incomplete parts could not be cleared. Check the R2 console",
  ]
}
final class R2XML: NSObject, XMLParserDelegate {
  var values: [String: [String]] = [:]
  var records: [[String: String]] = []
  private var record: [String: String]?
  private var text = ""
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes: [String: String]
  ) {
    text = ""
    if name == "Contents" { record = [:] }
  }
  func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if name == "Contents", let current = record {
      records.append(current)
      record = nil
    } else {
      values[name, default: []].append(text)
      record?[name] = text
    }
    text = ""
  }
  static func decode(_ data: Data) throws -> R2XML {
    let result = R2XML()
    let parser = XMLParser(data: data)
    parser.delegate = result
    parser.shouldResolveExternalEntities = false
    guard parser.parse() else { throw R2Failure(message: "R2 返回了无法读取的数据") }
    return result
  }
}
struct R2Client: Sendable {
  let credentials: ObjectCredentials
  let bucket: String
  #if SWIFT_PACKAGE
    var testReply: (@Sendable (URLRequest) async throws -> (Data, HTTPURLResponse))?
  #endif
  static func escape(_ value: String) -> String {
    value.addingPercentEncoding(
      withAllowedCharacters: CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~"))!
  }
  static func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  static func hmac(_ key: Data, _ value: String) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data(value.utf8), using: SymmetricKey(data: key)))
  }
  static func xmlEscape(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&apos;")
  }
  func request(
    _ method: String, key: String? = nil, query: [String: String] = [:], body: Data = Data(),
    headers: [String: String] = [:], date: Date = Date()
  ) throws -> URLRequest {
    guard credentials.accountID.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil,
      bucket.range(of: "^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", options: .regularExpression) != nil
    else { throw R2Failure(message: "请检查 R2 账户 ID 和存储桶名称") }
    if let key {
      guard !key.isEmpty, key.utf8.count <= 1024,
        !key.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
        !key.split(separator: "/", omittingEmptySubsequences: false).contains(where: {
          $0 == "." || $0 == ".."
        })
      else { throw R2Failure(message: "对象名称无效") }
    }
    guard !credentials.accessKey.isEmpty, !credentials.secretKey.isEmpty,
      !credentials.accessKey.unicodeScalars.contains(
        where: CharacterSet.controlCharacters.contains),
      !headers.values.contains(where: {
        $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
      })
    else {
      throw R2Failure(message: "R2 凭证或请求头无效", english: "Invalid R2 credential or request header")
    }
    let path =
      "/" + bucket
      + (key.map { "/" + $0.components(separatedBy: "/").map(Self.escape).joined(separator: "/") }
        ?? "")
    let pairs: [(String, String)] = query.map { (Self.escape($0.key), Self.escape($0.value)) }
    let sorted = pairs.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
    let canonicalQuery = sorted.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    let host = credentials.accountID + ".r2.cloudflarestorage.com"
    guard
      let url = URL(
        string: "https://" + host + path + (canonicalQuery.isEmpty ? "" : "?" + canonicalQuery))
    else { throw R2Failure(message: "R2 地址无效") }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    let timestamp = formatter.string(from: date)
    let day = String(timestamp.prefix(8))
    let digest = Self.hash(body)
    var signed = headers.reduce(into: [String: String]()) {
      $0[$1.key.lowercased()] = $1.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    signed["host"] = host
    signed["x-amz-date"] = timestamp
    signed["x-amz-content-sha256"] = digest
    let names = signed.keys.sorted()
    let signedNames = names.joined(separator: ";")
    let canonical = names.map { "\($0):\(signed[$0]!)\n" }.joined()
    let scope = day + "/auto/s3/aws4_request"
    let canonicalRequest = [method, path, canonicalQuery, canonical, signedNames, digest].joined(
      separator: "\n")
    let toSign = ["AWS4-HMAC-SHA256", timestamp, scope, Self.hash(Data(canonicalRequest.utf8))]
      .joined(separator: "\n")
    let signingKey = Self.hmac(
      Self.hmac(
        Self.hmac(Self.hmac(Data(("AWS4" + credentials.secretKey).utf8), day), "auto"), "s3"),
      "aws4_request")
    let signature = Self.hmac(signingKey, toSign).map { String(format: "%02x", $0) }.joined()
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.timeoutInterval = 120
    if method != "GET" && method != "HEAD" { request.httpBody = body }
    for (name, value) in signed { request.setValue(value, forHTTPHeaderField: name) }
    request.setValue(
      "AWS4-HMAC-SHA256 Credential=\(credentials.accessKey)/\(scope), SignedHeaders=\(signedNames), Signature=\(signature)",
      forHTTPHeaderField: "Authorization")
    return request
  }
  func execute(
    _ method: String, key: String? = nil, query: [String: String] = [:], body: Data = Data(),
    headers: [String: String] = [:]
  ) async throws -> (Data, HTTPURLResponse) {
    guard method == "GET" || method == "HEAD" || credentials.allowWrites else {
      throw R2Failure(message: "请先在账户设置中允许修改")
    }
    let outgoing = try request(method, key: key, query: query, body: body, headers: headers)
    let data: Data
    let incoming: URLResponse
    #if SWIFT_PACKAGE
      if let testReply {
        (data, incoming) = try await testReply(outgoing)
      } else {
        (data, incoming) = try await RequestSessions.shared.data(
          outgoing, proxy: credentials.proxy, transfer: true)
      }
    #else
      (data, incoming) = try await RequestSessions.shared.data(
        outgoing, proxy: credentials.proxy, transfer: true)
    #endif
    guard let response = incoming as? HTTPURLResponse else {
      throw R2Failure(message: "R2 没有返回 HTTP 响应")
    }
    guard (200..<300).contains(response.statusCode) else {
      let xml = try? R2XML.decode(data)
      throw R2Failure(
        message:
          "R2 \(response.statusCode) · \(xml?.values["Code"]?.first ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode))",
        status: response.statusCode)
    }
    return (data, response)
  }
  func list(prefix: String, continuation: String? = nil) async throws -> R2Page {
    var query = ["list-type": "2", "prefix": prefix, "delimiter": "/", "max-keys": "100"]
    if let continuation { query["continuation-token"] = continuation }
    let (data, _) = try await execute("GET", query: query)
    let xml = try R2XML.decode(data)
    return R2Page(
      objects: xml.records.compactMap { item in
        guard let key = item["Key"] else { return nil }
        return R2Object(
          key: key, size: Int64(item["Size"] ?? "0") ?? 0, modified: item["LastModified"] ?? "",
          etag: item["ETag"] ?? "")
      }, folders: (xml.values["Prefix"] ?? []).filter { $0 != prefix },
      next: xml.values["NextContinuationToken"]?.first)
  }
  func info(_ key: String) async throws -> [String: String] {
    let (_, response) = try await execute("HEAD", key: key)
    return response.allHeaderFields.reduce(into: [:]) {
      if let name = $1.key as? String { $0[name] = String(describing: $1.value) }
    }
  }
  func remove(_ key: String, expectedETag: String) async throws {
    guard !expectedETag.isEmpty else {
      throw R2Failure(
        message: "缺少对象版本信息，请刷新列表", english: "Missing object version. Refresh the list")
    }
    let (_, before) = try await execute("HEAD", key: key)
    guard before.value(forHTTPHeaderField: "ETag") == expectedETag else {
      throw R2Failure(
        message: "对象已经变化，请刷新后重新确认删除",
        english: "The object changed. Refresh and review the deletion again")
    }
    _ = try await execute("DELETE", key: key)
    do { _ = try await execute("HEAD", key: key) } catch let failure as R2Failure
      where failure.status == 404
    { return }
    throw R2Failure(
      message: "尚未确认对象已删除，请刷新后核对",
      english: "Deletion is not confirmed. Refresh the list before retrying")
  }
  func download(_ key: String, expectedETag: String? = nil) async throws -> URL {
    let headers = expectedETag.flatMap { $0.isEmpty ? nil : ["if-match": $0] } ?? [:]
    let request = try request("GET", key: key, headers: headers)
    let (temporary, response) = try await RequestSessions.shared.download(
      request, proxy: credentials.proxy)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw R2Failure(message: "下载失败，请检查权限与对象名称")
    }
    let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathComponent((key as NSString).lastPathComponent)
    try FileManager.default.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: temporary, to: target)
    return target
  }
  func ensureUnused(_ key: String) async throws {
    do {
      _ = try await info(key)
      throw R2Failure(message: "对象名称已存在，请换一个名称")
    } catch let error as R2Failure { if error.status != 404 { throw error } }
  }
  func copy(_ source: String, to destination: String, expectedETag: String? = nil) async throws {
    try await ensureUnused(destination)
    var headers = [
      "x-amz-copy-source": "/" + bucket + "/"
        + source.components(separatedBy: "/").map(Self.escape).joined(separator: "/")
    ]
    if let expectedETag, !expectedETag.isEmpty {
      headers["x-amz-copy-source-if-match"] = expectedETag
    }
    let (body, _) = try await execute("PUT", key: destination, headers: headers)
    let xml = try R2XML.decode(body)
    guard xml.values["Code"] == nil, let etag = xml.values["ETag"]?.first, !etag.isEmpty else {
      throw R2Failure(message: "R2 未完成复制，请刷新后重试")
    }
    let (_, copied) = try await execute("HEAD", key: destination)
    guard copied.value(forHTTPHeaderField: "ETag") == etag else {
      throw R2Failure(
        message: "新对象已发生变化，请刷新核对", english: "The copied object changed. Refresh and check it.")
    }
  }
  func upload(
    _ file: URL, key: String, contentType: String = "application/octet-stream",
    progress: @Sendable (Double) async -> Void
  ) async throws {
    try await ensureUnused(key)
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    let size = try handle.seekToEnd()
    try handle.seek(toOffset: 0)
    let metadata = try file.resourceValues(forKeys: [.isRegularFileKey])
    guard metadata.isRegularFile == true, size <= 10000 * 8 * 1024 * 1024 else {
      throw R2Failure(message: "请选择不超过 78 GiB 的普通文件", english: "Choose a regular file up to 78 GiB")
    }
    let block = 8 * 1024 * 1024
    if size <= block {
      let data = try handle.readToEnd() ?? Data()
      _ = try await execute(
        "PUT", key: key, body: data, headers: ["content-type": contentType, "if-none-match": "*"])
      let (_, saved) = try await execute("HEAD", key: key)
      guard saved.value(forHTTPHeaderField: "Content-Length").flatMap(UInt64.init) == size else {
        throw R2Failure(
          message: "上传结果尚未确认，请刷新后核对", english: "Upload not confirmed. Refresh before retrying")
      }
      await progress(1)
      return
    }
    let (initData, _) = try await execute(
      "POST", key: key, query: ["uploads": ""], headers: ["content-type": contentType])
    guard let uploadID = try R2XML.decode(initData).values["UploadId"]?.first, !uploadID.isEmpty
    else { throw R2Failure(message: "R2 没有返回分片上传 ID") }
    do {
      var tags: [String] = []
      var sent: UInt64 = 0
      while let data = try handle.read(upToCount: block), !data.isEmpty {
        try Task.checkCancellation()
        guard tags.count < 10000 else { throw R2Failure(message: "文件超过分片上传限制") }
        let (_, response) = try await execute(
          "PUT", key: key, query: ["uploadId": uploadID, "partNumber": String(tags.count + 1)],
          body: data)
        guard let etag = response.value(forHTTPHeaderField: "ETag") else {
          throw R2Failure(message: "上传分片缺少 ETag")
        }
        tags.append(etag)
        sent += UInt64(data.count)
        await progress(min(0.99, Double(sent) / Double(size)))
      }
      guard sent == size else {
        throw R2Failure(message: "上传期间本地文件发生变化", english: "The local file changed during upload")
      }
      let xml =
        "<CompleteMultipartUpload>"
        + tags.enumerated().map {
          "<Part><PartNumber>\($0.offset + 1)</PartNumber><ETag>\(Self.xmlEscape($0.element))</ETag></Part>"
        }.joined() + "</CompleteMultipartUpload>"
      let (data, _) = try await execute(
        "POST", key: key, query: ["uploadId": uploadID], body: Data(xml.utf8),
        headers: ["content-type": "application/xml", "if-none-match": "*"])
      let response = try R2XML.decode(data)
      guard response.values["Code"] == nil, response.values["ETag"]?.first?.isEmpty == false else {
        throw R2Failure(message: "R2 未确认分片上传完成，请刷新列表")
      }
      let (_, saved) = try await execute("HEAD", key: key)
      guard saved.value(forHTTPHeaderField: "Content-Length").flatMap(UInt64.init) == size else {
        throw R2Failure(
          message: "上传结果尚未确认，请刷新后核对", english: "Upload not confirmed. Refresh before retrying")
      }
      await progress(1)
    } catch {
      let failure = error
      do {
        let cleanup = Task.detached {
          _ = try await self.execute("DELETE", key: key, query: ["uploadId": uploadID])
        }
        try await cleanup.value
      } catch { throw R2Failure(message: "上传失败且未能清理未完成分片，请在 R2 控制台检查") }
      throw failure
    }
  }
  static func markdown(key: String, url: URL) -> String {
    let title = (key as NSString).lastPathComponent.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "]", with: "\\]").replacingOccurrences(of: "[", with: "\\[")
    return "![\(title)](<\(url.absoluteString)>)"
  }
  func publicURL(_ key: String) -> URL? {
    guard var parts = URLComponents(string: credentials.publicOrigin), parts.scheme == "https",
      parts.host != nil, parts.user == nil, parts.password == nil, parts.query == nil,
      parts.fragment == nil
    else { return nil }
    parts.percentEncodedPath =
      "/"
      + (parts.percentEncodedPath.split(separator: "/").map(String.init)
      + key.components(separatedBy: "/").map(Self.escape)).joined(separator: "/")
    return parts.url
  }
}
