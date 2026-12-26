import Foundation

struct PagesBindingField {
  let key, zh, en: String
  var required = true
  var title: String { zh }
}

enum PagesBindingKind: String, CaseIterable, Identifiable {
  case ai = "ai_bindings"
  case analytics = "analytics_engine_datasets"
  case browser = "browsers"
  case d1 = "d1_databases"
  case durable = "durable_object_namespaces"
  case hyperdrive = "hyperdrive_bindings"
  case kv = "kv_namespaces"
  case mtls = "mtls_certificates"
  case queue = "queue_producers"
  case r2 = "r2_buckets"
  case service = "services"
  case vectorize = "vectorize_bindings"
  var id: String { rawValue }
  func title(english: Bool) -> String {
    switch self {
    case .ai: return english ? "AI project" : "AI 项目"
    case .analytics: return "Analytics Engine"
    case .browser: return english ? "Browser Rendering" : "浏览器渲染"
    case .d1: return english ? "D1 database" : "D1 数据库"
    case .durable: return "Durable Object"
    case .hyperdrive: return "Hyperdrive"
    case .kv: return english ? "KV namespace" : "KV 命名空间"
    case .mtls: return english ? "mTLS certificate" : "mTLS 证书"
    case .queue: return english ? "Queue producer" : "队列生产者"
    case .r2: return english ? "R2 bucket" : "R2 存储桶"
    case .service: return english ? "Worker service" : "Worker 服务"
    case .vectorize: return english ? "Vectorize index" : "Vectorize 索引"
    }
  }
  var fields: [PagesBindingField] {
    switch self {
    case .ai: return [PagesBindingField(key: "project_id", zh: "AI 项目 ID", en: "AI project ID")]
    case .analytics: return [PagesBindingField(key: "dataset", zh: "数据集名称", en: "Dataset name")]
    case .browser: return []
    case .d1: return [PagesBindingField(key: "id", zh: "数据库 ID", en: "Database ID")]
    case .durable:
      return [
        PagesBindingField(
          key: "namespace_id", zh: "Durable Object 命名空间 ID", en: "Durable Object namespace ID")
      ]
    case .hyperdrive:
      return [PagesBindingField(key: "id", zh: "Hyperdrive ID", en: "Hyperdrive ID")]
    case .kv:
      return [PagesBindingField(key: "namespace_id", zh: "KV 命名空间 ID", en: "KV namespace ID")]
    case .mtls: return [PagesBindingField(key: "certificate_id", zh: "证书 ID", en: "Certificate ID")]
    case .queue: return [PagesBindingField(key: "name", zh: "队列名称", en: "Queue name")]
    case .r2:
      return [
        PagesBindingField(key: "name", zh: "存储桶名称", en: "Bucket name"),
        PagesBindingField(
          key: "jurisdiction", zh: "司法辖区（可选）", en: "Jurisdiction (optional)", required: false),
      ]
    case .service:
      return [
        PagesBindingField(key: "service", zh: "Worker 名称", en: "Worker name"),
        PagesBindingField(
          key: "environment", zh: "Worker 环境", en: "Worker environment", required: false),
        PagesBindingField(
          key: "entrypoint", zh: "入口类（可选）", en: "Entrypoint (optional)", required: false),
      ]
    case .vectorize: return [PagesBindingField(key: "index_name", zh: "索引名称", en: "Index name")]
    }
  }

  func entries(in project: JSON, environment: PagesEnvironment) throws -> [String: JSON] {
    let config = project["deployment_configs"][environment.rawValue]
    guard case .object = config else { throw DeckError.unexpected }
    let value = config[rawValue]
    if value == .null { return [:] }
    guard case .object(let map) = value,
      map.values.allSatisfy({
        if case .object = $0 { return true }
        return $0 == .null
      })
    else { throw DeckError.unexpected }
    return map.filter { $0.value != .null }
  }

  func entry(values: [String: String]) throws -> JSON {
    guard Set(values.keys).isSubset(of: Set(fields.map(\.key))) else { throw DeckError.unexpected }
    var result: JSON = [:]
    for field in fields {
      let value = (values[field.key] ?? "").trimmed
      guard !value.contains(where: \.isNewline), !value.contains("\0"),
        !field.required || !value.isEmpty
      else {
        throw DeckError("请检查 \(field.zh)", "Check \(field.en).")
      }
      if value.isEmpty {
        if self == .service && field.key == "environment" {
          result[field.key] = "production"
        } else {
          result[field.key] = .null
        }
      } else {
        result[field.key] = .string(value)
      }
    }
    return result
  }

  func normalized(_ entry: JSON) -> JSON {
    var result = entry.fields.filter { $0.value != .null }
    if self == .service && result["environment"] == nil { result["environment"] = "production" }
    return .object(result)
  }
}

extension PagesControls {
  func saveBinding(
    kind: PagesBindingKind, environment: PagesEnvironment, originalName: String?, name: String,
    value: JSON?, expected: JSON
  ) async throws -> JSON {
    guard api.allowWrites else { throw DeckError.denied }
    guard name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else {
      throw DeckError(
        "绑定名称仅支持字母、数字、下划线，且不能以数字开头",
        "Use letters, digits and underscores for a binding name. Start with a letter or underscore."
      )
    }
    if value == nil && originalName != name { throw DeckError.conflict }
    if let value {
      guard case .object = value,
        value.fields.values.allSatisfy({
          if case .string = $0 { return true }
          return $0 == .null
        }),
        Set(value.fields.keys).isSubset(of: Set(kind.fields.map(\.key)))
      else { throw DeckError.unexpected }
      _ = try kind.entry(values: value.fields.mapValues(\.string))
    }
    let before = try kind.entries(in: expected, environment: environment)
    if let originalName {
      guard before[originalName] != nil else { throw DeckError.conflict }
    } else if value == nil {
      throw DeckError.conflict
    }
    let current = try await read()
    guard !expected["id"].string.isEmpty, current["id"] == expected["id"],
      current["name"] == expected["name"],
      try kind.entries(in: current, environment: environment) == before
    else { throw DeckError.conflict }
    if value != nil && name != originalName {
      let config = current["deployment_configs"][environment.rawValue]
      let namespaces = PagesBindingKind.allCases.map(\.rawValue) + ["env_vars"]
      guard
        !namespaces.contains(where: { config[$0].fields[name] != nil && config[$0][name] != .null })
      else {
        throw DeckError("当前环境已使用此绑定名称", "This binding name is already used in this environment.")
      }
    }
    var changes: [String: JSON] = [name: value ?? .null]
    if let originalName, originalName != name { changes[originalName] = .null }
    // 只提交当前环境、当前类型的单条更改，不重发 env_vars 或隐藏密钥。
    let body: JSON = [
      "deployment_configs": .object([
        environment.rawValue: .object([kind.rawValue: .object(changes)])
      ])
    ]
    _ = try await api.json("PATCH", project, body: body)
    let after = try await read()
    let observed = try kind.entries(in: after, environment: environment)
    var wanted = before
    if let originalName { wanted[originalName] = nil }
    wanted[name] = value
    guard observed.mapValues(kind.normalized) == wanted.mapValues(kind.normalized) else {
      throw DeckError(
        "绑定已提交，但未能核对保存结果，请刷新检查",
        "Binding submitted, but verification failed. Refresh and review it.")
    }
    let currentEnvironment = current["deployment_configs"][environment.rawValue]
    let afterEnvironment = after["deployment_configs"][environment.rawValue]
    guard current["id"] == after["id"],
      current["deployment_configs"].fields.filter({ $0.key != environment.rawValue })
        == after["deployment_configs"].fields.filter({ $0.key != environment.rawValue }),
      currentEnvironment.fields.filter({ $0.key != kind.rawValue })
        == afterEnvironment.fields.filter({ $0.key != kind.rawValue })
    else {
      throw DeckError(
        "绑定已提交，其他配置同时发生变化，请刷新核对",
        "Binding submitted, but other settings changed. Refresh to review.")
    }
    return after
  }
}
