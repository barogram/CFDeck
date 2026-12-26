import Foundation

enum DraftInput: Equatable {
  case text, secret, integer, rating, toggle, jsonObject, jsonArray, tags
  case choice([String])
}
struct DraftField: Identifiable {
  let key: String
  let zh: String
  let en: String
  var type: DraftInput = .text
  var required = false
  var immutable = false
  var initial = ""
  var id: String { key }
}
struct ResourceDraft {
  let kind: Resource
  let original: JSON?
  let fields: [DraftField]
  var values: [String: String]
  var edited = Set<String>()
  init(kind: Resource, row: JSON?, accountID: String) {
    self.kind = kind
    original = row
    let editing = row != nil
    var f: [DraftField] = []
    switch kind {
    case .zones:
      f =
        editing
        ? [DraftField(key: "paused", zh: "暂停 Cloudflare", en: "Pause Cloudflare", type: .toggle)]
        : [
          DraftField(key: "name", zh: "站点域名", en: "Zone name", required: true),
          DraftField(
            key: "accountID", zh: "账户 ID", en: "Account ID", required: true, immutable: true,
            initial: accountID),
          DraftField(
            key: "type", zh: "类型", en: "Type", type: .choice(["full", "partial", "secondary"]),
            initial: "full"),
        ]
    case .buckets:
      if !editing {
        f.append(DraftField(key: "name", zh: "存储桶名称", en: "Bucket name", required: true))
      }
      f += [
        DraftField(
          key: "storageClass", zh: "默认存储类型", en: "Default storage class",
          type: .choice(["Standard", "InfrequentAccess"]), initial: "Standard")
      ]
      if !editing {
        f.append(
          DraftField(
            key: "locationHint", zh: "位置提示", en: "Location hint",
            type: .choice(["", "wnam", "enam", "weur", "eeur", "apac", "oc"])))
      }
    case .bucketDomains:
      if !editing {
        f += [
          DraftField(key: "domain", zh: "自定义域名", en: "Custom domain", required: true),
          DraftField(key: "zoneId", zh: "域名 ID", en: "Zone ID", required: true),
        ]
      }
      f += [
        DraftField(
          key: "enabled", zh: "公开访问", en: "Public access", type: .toggle, initial: "false"),
        DraftField(
          key: "minTLS", zh: "最低 TLS 版本", en: "Minimum TLS",
          type: .choice(["1.0", "1.1", "1.2", "1.3"]), initial: "1.2"),
        DraftField(key: "ciphers", zh: "密码套件 JSON", en: "Cipher suites JSON", type: .jsonArray),
      ]
    case .registrar:
      f = [DraftField(key: "auto_renew", zh: "自动续费", en: "Auto renew", type: .toggle)]
    case .workers:
      f = [
        DraftField(key: "name", zh: "Worker 名称", en: "Worker name", required: true),
        DraftField(key: "logpush", zh: "日志推送", en: "Logpush", type: .toggle),
        DraftField(
          key: "observability", zh: "可观测性 JSON", en: "Observability JSON", type: .jsonObject),
        DraftField(key: "tags", zh: "标签（每行一个）", en: "Tags (one per line)", type: .tags),
      ]
    case .workerDomains:
      f = [
        DraftField(key: "hostname", zh: "主机名", en: "Hostname", required: true, immutable: editing),
        DraftField(key: "service", zh: "Worker 名称", en: "Worker name", required: true),
        DraftField(key: "zone_id", zh: "域名 ID", en: "Zone ID", immutable: editing),
        DraftField(
          key: "enabled", zh: "启用主机路由", en: "Enable hostname routing", type: .toggle,
          initial: "true"),
        DraftField(
          key: "previews_enabled", zh: "启用预览路由", en: "Enable preview routing", type: .toggle),
      ]
    case .workerRoutes:
      f = [
        DraftField(key: "pattern", zh: "路由模式", en: "Route pattern", required: true),
        DraftField(key: "script", zh: "Worker 脚本名称", en: "Worker script name"),
      ]
    case .secrets:
      f = [
        DraftField(key: "name", zh: "变量名", en: "Binding name", required: true, immutable: editing),
        DraftField(key: "text", zh: "新的密钥值", en: "New secret value", type: .secret, required: true),
      ]
    case .pages:
      f.append(DraftField(key: "name", zh: "Pages 项目名称", en: "Pages project name", required: true))
      f += [
        DraftField(
          key: "production_branch", zh: "生产分支", en: "Production branch", required: true,
          initial: "main"),
        DraftField(
          key: "build_config", zh: "构建配置 JSON", en: "Build configuration JSON", type: .jsonObject),
        DraftField(key: "source", zh: "Git 来源 JSON", en: "Git source JSON", type: .jsonObject),
      ]
    case .pageDomains:
      f = [DraftField(key: "name", zh: "自定义域名", en: "Custom domain", required: true)]
    case .logs:
      f = [
        DraftField(key: "feedback", zh: "反馈（−1 到 1）", en: "Feedback (−1 to 1)", type: .rating),
        DraftField(key: "score", zh: "评分（0 到 100）", en: "Score (0 to 100)", type: .rating),
      ]
    case .gatewayDomains:
      f = [
        DraftField(key: "domain", zh: "网关域名", en: "Gateway domain", required: true),
        DraftField(key: "zone_id", zh: "域名 ID", en: "Zone ID", required: true),
        DraftField(
          key: "minTLS", zh: "最低 TLS 版本", en: "Minimum TLS",
          type: .choice(["1.0", "1.1", "1.2", "1.3"]), initial: "1.2"),
      ]
    case .gateways:
      if !editing { f.append(DraftField(key: "id", zh: "网关标识", en: "Gateway ID", required: true)) }
      f += [
        DraftField(
          key: "authentication", zh: "要求鉴权", en: "Require authentication", type: .toggle,
          immutable: editing && row?["authentication"] == .bool(true), initial: "true"),
        DraftField(key: "collect_logs", zh: "记录日志", en: "Collect logs", type: .toggle),
        DraftField(
          key: "cache_ttl", zh: "缓存秒数", en: "Cache TTL", type: .integer, required: true,
          initial: "0"),
        DraftField(
          key: "cache_invalidate_on_update", zh: "更新时清理缓存", en: "Invalidate cache on update",
          type: .toggle),
        DraftField(
          key: "rate_limiting_interval", zh: "限流间隔（秒）", en: "Rate limit interval (seconds)",
          type: .integer, required: true, initial: "60"),
        DraftField(
          key: "rate_limiting_limit", zh: "限流请求数", en: "Rate limit count", type: .integer,
          required: true, initial: "100"),
        DraftField(
          key: "rate_limiting_technique", zh: "限流模式", en: "Rate limit technique",
          type: .choice(["fixed", "sliding"]), initial: "fixed"),
        DraftField(
          key: "byok_only", zh: "仅使用自带服务商密钥", en: "Use customer provider keys only", type: .toggle),
      ]
    case .routes:
      f = [DraftField(key: "name", zh: "路由名称", en: "Route name", required: true)]
      if !editing {
        f.append(
          DraftField(
            key: "elements", zh: "路由元素 JSON", en: "Route elements JSON", type: .jsonArray,
            required: true))
      }
    case .routeVersions:
      f = [
        DraftField(
          key: "elements", zh: "路由元素 JSON", en: "Route elements JSON", type: .jsonArray,
          required: true)
      ]
    case .aliases:
      f = [
        DraftField(key: "name", zh: "别名", en: "Alias name", required: true),
        DraftField(
          key: "models", zh: "模型列表 JSON", en: "Models JSON", type: .jsonArray, required: true),
        DraftField(key: "routing", zh: "路由配置 JSON", en: "Routing JSON", type: .jsonObject),
      ]
    default: break
    }
    fields = f
    values = Dictionary(
      uniqueKeysWithValues: f.map { field in
        let key = field.key
        let source = row?[key] ?? .null
        let value: String
        if field.type == .secret {
          value = ""
        } else if key == "storageClass", let legacy = row?["storage_class"], legacy != .null {
          value = legacy.string
        } else if field.type == .tags {
          value = source.items.map(\.string).joined(separator: "\n")
        } else if source != .null {
          value =
            field.type == .jsonObject || field.type == .jsonArray ? source.pretty : source.string
        } else if field.type == .toggle {
          value = field.initial.isEmpty ? "false" : field.initial
        } else {
          value = field.initial
        }
        return (key, value)
      })
  }
  mutating func set(_ key: String, _ value: String) {
    values[key] = value
    edited.insert(key)
  }
  private func invalid(_ zh: String, _ en: String) -> DeckError { DeckError(zh, en) }
  func payload() throws -> JSON {
    guard !fields.isEmpty else { throw DeckError.denied }
    var result: [String: JSON] = [:]
    let editing = original != nil
    let preservedKeys: [String]
    switch kind {
    case .gateways:
      preservedKeys = [
        "authentication", "byok_only", "cache_invalidate_on_update", "cache_ttl", "collect_logs",
        "dlp", "guardrails", "log_classification", "log_management", "log_management_strategy",
        "logpush", "logpush_public_key", "multiprovider_enabled", "otel", "rate_limiting_interval",
        "rate_limiting_limit", "rate_limiting_technique", "retry_backoff", "retry_delay",
        "retry_max_attempts", "spend_limits", "store_id", "stripe", "workers_ai_billing_mode",
        "zdr",
      ]
    case .aliases: preservedKeys = ["name", "models", "routing"]
    case .bucketDomains: preservedKeys = ["enabled", "minTLS", "ciphers"]
    default: preservedKeys = []
    }
    if editing, let original {
      for key in preservedKeys { if let value = original.fields[key] { result[key] = value } }
    }
    let put = [.gateways, .workerRoutes, .bucketDomains, .aliases, .secrets, .workerDomains]
      .contains(kind)
    for field in fields {
      let raw = values[field.key] ?? ""
      let value = field.type == .secret ? raw : raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if editing && !put && !edited.contains(field.key) { continue }
      if editing && put && !edited.contains(field.key) && field.type != .secret {
        if let value = original?.fields[field.key] { result[field.key] = value }
        continue
      }
      if field.type == .tags {
        if value.isEmpty && !editing { continue }
        let tags = value.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter {
          !$0.isEmpty
        }
        guard tags.count <= 8, Set(tags).count == tags.count,
          tags.allSatisfy({ $0.count <= 1024 && !$0.contains(",") && !$0.contains("&") })
        else {
          throw invalid("最多 8 个标签，不可重复或包含逗号和 &", "Use up to 8 unique tags without commas or &.")
        }
        result[field.key] = .array(tags.map(JSON.string))
        continue
      }
      if value.isEmpty {
        if field.type == .rating && edited.contains(field.key) {
          result[field.key] = .null
          continue
        }
        if field.required { throw invalid("请填写\(field.zh)", "Enter \(field.en)") }
        if editing && edited.contains(field.key)
          && (field.type == .jsonObject || field.type == .jsonArray)
        {
          throw invalid("请用 {} 或 [] 明确清空配置", "Use {} or [] to explicitly clear a configuration")
        }
        continue
      }
      let parsed: JSON
      switch field.type {
      case .toggle:
        guard value == "true" || value == "false" else {
          throw invalid("开关值无效", "Invalid toggle value")
        }
        parsed = .bool(value == "true")
      case .rating:
        guard value.range(of: #"^-?\d+(?:\.\d+)?$"#, options: .regularExpression) != nil,
          let rating = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
          (field.key == "feedback" ? (-1...1) : (0...100)).contains(rating)
        else { throw invalid("请检查\(field.zh)", "Check \(field.en)") }
        parsed = .number(rating)
      case .integer:
        guard let integer = Int(value), integer >= 0, integer <= Int(Int32.max) else {
          throw invalid("\(field.zh)需为有效非负整数", "\(field.en) must be a nonnegative integer")
        }
        parsed = .number(Decimal(integer))
      case .jsonObject, .jsonArray:
        guard value.utf8.count <= 256 * 1024 else {
          throw invalid("JSON 超过 256 KiB", "JSON exceeds 256 KiB")
        }
        do { parsed = try JSON(data: Data(value.utf8)) } catch {
          throw invalid("\(field.zh)的 JSON 无效", "Invalid JSON in \(field.en)")
        }
        if field.type == .jsonArray {
          guard case .array = parsed else {
            throw invalid("需要 JSON 数组", "A JSON array is required")
          }
        } else {
          guard case .object = parsed else {
            throw invalid("需要 JSON 对象", "A JSON object is required")
          }
        }
      case .choice(let options):
        guard options.contains(value) else { throw invalid("选项无效", "Invalid option") }
        parsed = .string(value)
      default: parsed = .string(value)
      }
      result[field.key] = parsed
    }
    func checked(_ condition: Bool, _ zh: String, _ en: String) throws {
      guard condition else { throw invalid(zh, en) }
    }
    for key in ["accountID", "zoneId", "zone_id"] where result[key] != nil {
      try checked(
        result[key]!.string.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil,
        "账户或域名 ID 应为 32 位十六进制", "Account or zone ID must contain 32 hexadecimal digits")
    }
    for key in ["domain", "hostname"] where result[key] != nil {
      try checked(Self.hostname(result[key]!.string), "请输入有效的完整域名", "Enter a valid full hostname")
    }
    if let name = result["name"]?.string {
      if [.zones, .pageDomains].contains(kind) {
        try checked(Self.hostname(name), "请输入有效域名", "Enter a valid domain")
      }
      if kind == .buckets {
        try checked(
          name.range(of: "^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", options: .regularExpression) != nil,
          "存储桶名称为 3 至 63 位小写字母、数字或连字符",
          "Bucket names require 3 to 63 lowercase letters, digits or hyphens")
      }
      if kind == .pages {
        try checked(
          name.range(of: "^[a-z0-9][a-z0-9-]*$", options: .regularExpression) != nil,
          "项目名称只能使用小写字母、数字和连字符", "Use lowercase letters, digits and hyphens for the project name")
      }
      if kind == .workers {
        try checked(
          name.count <= 255
            && name.range(of: "^[a-z0-9_][a-z0-9_-]*$", options: .regularExpression) != nil,
          "Worker 名称只能使用小写字母、数字、下划线和连字符，不能以连字符开头，最长 255 个字符",
          "Use up to 255 lowercase letters, digits, underscores or hyphens. Do not start with a hyphen."
        )
      }
      if kind == .aliases {
        try checked(
          name.count <= 64
            && name.range(of: "^[a-z0-9]+(?:[._-][a-z0-9]+)*$", options: .regularExpression) != nil,
          "模型别名格式无效", "Invalid model alias")
      }
    }
    if kind == .zones && !editing {
      result["account"] = ["id": result.removeValue(forKey: "accountID") ?? .null]
    }
    if kind == .secrets { result["type"] = "secret_text" }
    if kind == .aliases, let routing = result["routing"], routing != .null {
      try checked(
        Set(routing.fields.keys).isSubset(of: ["algorithm", "mode"])
          && (routing["algorithm"] == .null
            || ["preferred", "smart"].contains(routing["algorithm"].string))
          && (routing["mode"] == .null || ["cost", "best"].contains(routing["mode"].string)),
        "别名路由配置无效", "Invalid alias routing configuration")
    }
    if kind == .gateways {
      if !editing {
        try checked(
          result["authentication"] == .bool(true), "新网关必须启用鉴权",
          "New gateways require authentication")
      }
      if let id = result["id"]?.string {
        try checked(
          !id.isEmpty && id.count <= 64
            && id.range(of: "^[a-z0-9_]+(?:-[a-z0-9_]+)*$", options: .regularExpression) != nil,
          "网关标识可使用小写字母、数字、下划线与单个分隔连字符",
          "Use lowercase letters, digits, underscores and single separating hyphens")
      }
    }
    if kind == .workerRoutes {
      let pattern = result["pattern"]?.string ?? ""
      try checked(
        !pattern.isEmpty && !pattern.contains("\n") && pattern.contains("."), "请填写完整路由匹配模式",
        "Enter a complete route pattern")
      if editing && (values["script"] ?? "").isEmpty { result["script"] = .null }
    }
    if let elements = result["elements"] { try Self.validateElements(elements) }
    if kind == .aliases, let models = result["models"] {
      try checked((1...50).contains(models.items.count), "模型数量需为 1 至 50", "Choose 1 to 50 models")
      for model in models.items {
        try checked(
          !model["model"].string.isEmpty && model["model"].string.count <= 256
            && Set(model.fields.keys).isSubset(of: ["model", "providers"]), "模型格式无效",
          "Invalid model configuration")
        if model["providers"] != .null {
          try checked(
            (1...64).contains(model["providers"].items.count)
              && model["providers"].items.allSatisfy {
                $0.string.range(of: "^[a-z0-9-]{1,64}$", options: .regularExpression) != nil
              }, "服务商列表格式无效", "Invalid provider list")
        }
      }
    }
    if let original, !put {
      result = result.filter { original[$0.key] != $0.value }
    }
    try checked(!result.isEmpty, "没有需要保存的修改", "No changes to save")
    return .object(result)
  }
  static func hostname(_ value: String) -> Bool {
    value.utf8.count <= 253 && value.contains(".")
      && value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
        $0.range(of: "^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$", options: .regularExpression)
          != nil
      }
  }
  static func validateElements(_ value: JSON) throws {
    func reject() -> DeckError {
      DeckError(
        "路由需要唯一元素 ID、一个 start、至少一个 end，以及有效的输出目标",
        "Routes require unique IDs, one start, at least one end and valid output targets")
    }
    let elements = value.items
    let ids = elements.map { $0["id"].string }
    guard !elements.isEmpty, !ids.contains(""), Set(ids).count == ids.count,
      elements.filter({ $0["type"].string == "start" }).count == 1,
      elements.contains(where: { $0["type"].string == "end" })
    else { throw reject() }
    for element in elements {
      let type = element["type"].string
      guard ["start", "end", "model", "rate", "conditional", "percentage"].contains(type),
        case .object = element["outputs"]
      else { throw reject() }
      for output in element["outputs"].fields.values {
        guard ids.contains(output["elementId"].string) else { throw reject() }
      }
      if type == "start" && element["outputs"]["next"] == .null { throw reject() }
      if ["rate", "model"].contains(type) {
        guard element["outputs"]["success"] != .null, element["outputs"]["fallback"] != .null,
          case .object = element["properties"]
        else { throw reject() }
      }
      if type == "model" {
        guard !element["properties"]["provider"].string.isEmpty,
          !element["properties"]["model"].string.isEmpty,
          Decimal(string: element["properties"]["timeout"].string) != nil,
          Decimal(string: element["properties"]["retries"].string) != nil
        else { throw reject() }
      }
    }
  }
}
