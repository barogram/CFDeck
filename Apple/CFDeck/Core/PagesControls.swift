import Foundation

enum PagesEnvironment: String, CaseIterable, Identifiable {
  case production, preview
  var id: String { rawValue }
}

struct PagesControls {
  let api: API
  let project: String

  init(api: API, project: String) {
    self.api = api
    self.project = project.hasSuffix("/deployments") ? String(project.dropLast(12)) : project
  }

  func read() async throws -> JSON { try await api.json("GET", project) }

  static func variables(_ project: JSON, environment: PagesEnvironment) throws -> [String: JSON] {
    let config = project["deployment_configs"][environment.rawValue]
    guard case .object = config else { throw DeckError.unexpected }
    // 未设置变量时 Pages 可能省略 env_vars，仍允许首次添加。
    let value = config["env_vars"]
    if value == .null { return [:] }
    guard case .object(let vars) = value else { throw DeckError.unexpected }
    return vars
  }

  func saveVariable(
    environment: PagesEnvironment, name: String, value: String?, secret: Bool,
    expected: JSON, creating: Bool = false
  ) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    guard name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else {
      throw DeckError(
        "变量名仅支持字母、数字和下划线，且不能以数字开头",
        "Use letters, digits and underscores. Start with a letter or underscore.")
    }
    let current = try await read()
    let original = try Self.variables(expected, environment: environment)
    let existing = try Self.variables(current, environment: environment)
    guard existing == original else { throw DeckError.conflict }
    if creating && existing[name] != nil {
      throw DeckError("此变量已存在，请打开后修改", "This variable already exists. Open it to edit.")
    }
    if !creating && existing[name] == nil { throw DeckError.conflict }
    let next: JSON =
      value.map { ["type": .string(secret ? "secret_text" : "plain_text"), "value": .string($0)] }
      ?? .null
    // Pages PATCH 按变量名合并，null 删除单键，避免把服务器隐藏的密钥重新写回。
    let patch: JSON = [
      "deployment_configs": .object([environment.rawValue: ["env_vars": .object([name: next])]])
    ]
    do {
      _ = try await api.json("PATCH", project, body: patch)
    } catch let error as DeckError where secret && value?.isEmpty == false {
      let sensitive = value ?? ""
      throw DeckError(
        error.zh.replacingOccurrences(of: sensitive, with: "•••"),
        error.en.replacingOccurrences(of: sensitive, with: "•••"), status: error.status)
    }
    let updated = try await read()
    let after = try Self.variables(updated, environment: environment)
    guard existing.filter({ $0.key != name }) == after.filter({ $0.key != name }) else {
      throw DeckError(
        "变量已提交，但其他变量发生变化，请刷新核对",
        "The variable was submitted, but other variables changed. Refresh to review.")
    }
    if let value {
      guard let saved = after[name],
        saved["type"].string == (secret ? "secret_text" : "plain_text"),
        secret || saved["value"].string == value
      else { throw DeckError.unexpected }
    } else if after[name] != nil {
      throw DeckError.unexpected
    }
    return updated
  }

  func saveBuild(
    expected: JSON, branch: String, command: String, output: String, root: String, caching: Bool
  ) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    guard !branch.trimmed.isEmpty, !branch.contains(where: \.isNewline) else {
      throw DeckError("请填写有效生产分支", "Enter a valid production branch")
    }
    let current = try await read()
    guard current["build_config"] == expected["build_config"],
      current["production_branch"] == expected["production_branch"]
    else { throw DeckError.conflict }
    let build: JSON = [
      "build_command": .string(command), "destination_dir": .string(output.trimmed),
      "root_dir": .string(root.trimmed), "build_caching": .bool(caching),
    ]
    _ = try await api.json(
      "PATCH", project, body: ["production_branch": .string(branch.trimmed), "build_config": build])
    let updated = try await read()
    guard updated["production_branch"].string == branch.trimmed,
      build.fields.allSatisfy({ updated["build_config"][$0.key] == $0.value })
    else { throw DeckError.unexpected }
    return updated
  }

  func saveFunctions(environment: PagesEnvironment, date: String, flags: [String], expected: JSON)
    async throws -> JSON
  {
    guard api.allowWrites else { throw DeckError.denied }
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.dateFormat = "yyyy-MM-dd"
    parser.isLenient = false
    guard let parsed = parser.date(from: date), parser.string(from: parsed) == date,
      flags.allSatisfy({ !$0.trimmed.isEmpty && !$0.contains(where: \.isWhitespace) })
    else {
      throw DeckError("请检查兼容性日期和标记", "Check the compatibility date and flags")
    }
    let current = try await read()
    guard
      current["deployment_configs"][environment.rawValue]
        == expected["deployment_configs"][environment.rawValue]
    else {
      throw DeckError.conflict
    }
    let patch: JSON = [
      "compatibility_date": .string(date), "compatibility_flags": .array(flags.map(JSON.string)),
      "always_use_latest_compatibility_date": .bool(false),
    ]
    _ = try await api.json(
      "PATCH", project, body: ["deployment_configs": .object([environment.rawValue: patch])])
    let updated = try await read()
    guard
      patch.fields.allSatisfy({
        updated["deployment_configs"][environment.rawValue][$0.key] == $0.value
      })
    else { throw DeckError.unexpected }
    return updated
  }

  func deploy(branch: String, expected: JSON) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    let branch = branch.trimmed
    guard !branch.isEmpty, !branch.contains(where: \.isNewline) else {
      throw DeckError("请填写有效 Git 分支", "Enter a valid Git branch")
    }
    let current = try await read()
    guard ["github", "gitlab"].contains(current["source"]["type"].string) else {
      throw DeckError("此项目未连接 Git 仓库", "This project is not connected to a Git repository")
    }
    guard current["source"] == expected["source"],
      current["production_branch"] == expected["production_branch"]
    else {
      throw DeckError.conflict
    }
    let boundary = "CFDeck-" + UUID().uuidString
    let body = Data(
      "--\(boundary)\r\nContent-Disposition: form-data; name=\"branch\"\r\n\r\n\(branch)\r\n--\(boundary)--\r\n"
        .utf8)
    let data = try await api.request(
      "POST", project + "/deployments", body: body,
      contentType: "multipart/form-data; boundary=" + boundary)
    let value = try JSON(data: data)["result"]
    guard !value["id"].string.isEmpty else { throw DeckError.unexpected }
    let saved = try await api.json("GET", project + "/deployments/" + value["id"].string.segment)
    guard saved["id"] == value["id"] else { throw DeckError.unexpected }
    return saved
  }

  func purgeCache() async throws {
    guard api.allowWrites else { throw DeckError.denied }
    _ = try await api.request("POST", project + "/purge_build_cache")
  }

  func logs(deployment: String) async throws -> JSON {
    let value = try await api.json(
      "GET", project + "/deployments/" + deployment.segment + "/history/logs")
    guard case .array = value["data"] else { throw DeckError.unexpected }
    return value
  }
}
