import Foundation

struct WorkerVersions {
  let api: API
  let name: String
  var base: String { api.root + "/workers/workers/" + name.segment + "/versions" }

  func latest() async throws -> JSON? {
    let list = try await api.json("GET", base, query: ["page": "1", "per_page": "1"])
    guard case .array(let items) = list else { throw DeckError.unexpected }
    if items.isEmpty { return nil }
    let result = try await api.json("GET", base + "/latest")
    guard !result["id"].string.isEmpty else { throw DeckError.unexpected }
    return result
  }

  static func variablePatch(_ key: String, text: String?, expected: JSON, adding: Bool) throws
    -> JSON
  {
    guard key.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else {
      throw DeckError(
        "请使用字母、数字和下划线，首位不能是数字", "Use letters, digits or underscores. Do not start with a digit.")
    }
    let previous = expected["env"][key]
    guard
      (adding && previous == .null && text != nil) || (!adding && previous["type"] == "plain_text"),
      !adding || !expected["bindings"].items.contains(where: { $0["name"].string == key })
    else { throw DeckError("变量名已被其他绑定占用，或原绑定已更改", "Binding name is in use or has changed.") }
    if let text, previous["text"] == .string(text) {
      throw DeckError("没有需要保存的修改", "No changes to save.")
    }
    // 只合并指定键，不能通过读回的 bindings 数组重建密钥。
    let next: JSON = text.map { ["type": "plain_text", "text": .string($0)] } ?? .null
    return ["env": .object([key: next])]
  }

  static func moduleBody(data: Data, message: String, expected: JSON?) throws -> JSON {
    guard !data.isEmpty, data.count <= 10 * 1024 * 1024, String(data: data, encoding: .utf8) != nil,
      message.utf8.count <= 1000
    else {
      throw DeckError(
        "请选择 10 MiB 以内的 UTF-8 脚本，说明不超过 1000 字节",
        "Use a UTF-8 script up to 10 MiB and a message up to 1,000 bytes.")
    }
    let entry = expected?["main_module"].string ?? "index.js"
    guard !entry.isEmpty, !entry.contains("..") else { throw DeckError.unexpected }
    var body: JSON = [
      "main_module": .string(entry),
      "modules": [
        [
          "name": .string(entry), "content_type": "application/javascript+module",
          "content_base64": .string(data.base64EncodedString()),
        ]
      ],
    ]
    if !message.trimmed.isEmpty {
      body["annotations"] = ["workers/message": .string(message.trimmed)]
    }
    return body
  }

  func create(expected: JSON?, body: JSON) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    let current = try await latest()
    guard current?["id"] == expected?["id"], !body.fields.isEmpty else { throw DeckError.conflict }
    if let current, body["modules"] != .null {
      // 整个 modules 数组会被替换，不允许单文件上传丢掉其他模块或资产配置。
      let full = try await api.json(
        "GET", base + "/latest", query: ["include": "modules,sourcemaps"])
      guard full["id"] == current["id"], full["modules"].items.count == 1,
        let module = full["modules"].items.first, module["name"] == body["main_module"],
        module["content_type"] == "application/javascript+module", full["assets"] == .null
      else {
        throw DeckError(
          "此版本含其他模块或静态资源，无法只替换一个文件", "This version cannot be replaced with a single module.")
      }
    }
    let submitted = try await api.json(
      current == nil ? "POST" : "PATCH",
      current == nil ? base : base + "/latest", query: ["deploy": "false"], body: body)
    let note = DeckError(
      "已提交版本，请刷新核对，未请求部署。", "Version submitted. Refresh to verify. No deployment was requested.")
    let id = submitted["id"].string
    guard !id.isEmpty, id != current?["id"].string else { throw note }
    do {
      let saved = try await api.json("GET", base + "/" + id.segment)
      guard saved["id"] == submitted["id"] else { throw note }
      for (key, value) in body["env"].fields {
        let actual = saved["env"][key]
        guard
          value == .null
            ? actual == .null : (value["type"] == actual["type"] && value["text"] == actual["text"])
        else { throw note }
      }
      return saved
    } catch { throw note }
  }

  func delete(id: String, confirmation: String) async throws {
    guard api.allowWrites, UUID(uuidString: id) != nil, id == confirmation else {
      throw DeckError.denied
    }
    let path = base + "/" + id.segment
    let version = try await api.json("GET", path)
    guard version["id"].string == id else { throw DeckError.conflict }
    let deployments = try await api.json(
      "GET", api.root + "/workers/scripts/" + name.segment + "/deployments")
    guard case .array(let history) = deployments["deployments"] else { throw DeckError.unexpected }
    if let active = history.first {
      guard case .array(let entries) = active["versions"] else { throw DeckError.unexpected }
      guard entries.allSatisfy({ !$0["version_id"].string.isEmpty }) else {
        throw DeckError.unexpected
      }
      guard !entries.contains(where: { $0["version_id"].string == id }) else {
        throw DeckError("此版本仍在部署中，无法删除", "This version is currently deployed.")
      }
    }
    _ = try await api.request("DELETE", path)
  }
}

extension WorkerVersions {
  init(endpoint: Endpoint) {
    let parent = (endpoint.path as NSString).deletingLastPathComponent
    let script = (parent as NSString).lastPathComponent
    self.init(api: endpoint.api, name: script.removingPercentEncoding ?? script)
  }
}
