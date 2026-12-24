import SwiftUI
import UniformTypeIdentifiers

struct WorkersAILab: View {
  let api: API
  let accountID: String
  @Environment(\.locale) private var locale
  @State private var models: [[String: Any]] = []
  @State private var search = ""
  @State private var page = 1
  @State private var input = ""
  @State private var result = ""
  @State private var error: String?
  @State private var busy = false
  @State private var audioImport = false
  @State private var approveEmbed = false
  @State private var audio: Data?
  @State private var approveAudio = false
  private var root: String { "/accounts/\(accountID)/ai" }
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    List {
      UsageCard(api: api, accountID: accountID, metric: .neurons)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      Section("BGE · bge-base-en-v1.5") {
        TextField(text("需要生成向量的文本", "Text to embed"), text: $input, axis: .vertical).lineLimit(
          3...8)
        Button(text("生成向量…", "Generate embedding…")) { approveEmbed = true }.disabled(
          !api.allowWrites || busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      Section("Whisper") {
        Button(text("选择 WAV 文件…", "Choose WAV file…")) { audioImport = true }.disabled(
          !api.allowWrites || busy)
        Text(text("WAV 格式，最大 2 MiB", "WAV format, up to 2 MiB")).font(.caption).foregroundStyle(
          .secondary)
      }
      if !result.isEmpty {
        Section(text("结果", "Result")) {
          Text(result).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        }
      }
      Section(text("模型目录", "Model catalog")) {
        TextField(text("搜索模型", "Search models"), text: $search).textInputAutocapitalization(.never)
          .onSubmit {
            page = 1
            Task { await loadModels() }
          }
        Button(text("搜索", "Search")) {
          page = 1
          Task { await loadModels() }
        }.disabled(busy)
        ForEach(Array(models.enumerated()), id: \.offset) { _, model in
          VStack(alignment: .leading) {
            Text(model["name"] as? String ?? "").font(.headline)
            if let description = model["description"] as? String {
              Text(description).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        HStack {
          Button(text("上一页", "Previous")) {
            page -= 1
            Task { await loadModels() }
          }.disabled(page <= 1 || busy)
          Spacer()
          Text(String(page)).monospacedDigit()
          Spacer()
          Button(text("下一页", "Next")) {
            page += 1
            Task { await loadModels() }
          }.disabled(models.count < 15 || busy)
        }
      }
    }.navigationTitle("Workers AI")
      .overlay { if busy { ProgressView() } }
      .task { await loadModels() }
      .confirmationDialog(
        text("发送文本进行推理", "Run text inference"), isPresented: $approveEmbed,
        titleVisibility: .visible
      ) {
        Button(text("生成向量", "Generate embedding")) { Task { await embed() } }
      } message: {
        Text(
          text(
            "将文本发送至 Cloudflare，可能消耗免费额度或产生费用",
            "Sends text to Cloudflare and can consume quota or incur charges"))
      }
      .fileImporter(isPresented: $audioImport, allowedContentTypes: [.wav]) { response in
        do {
          let url = try response.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          guard size <= 2 * 1024 * 1024 else {
            throw aiError(text("文件超过 2 MiB", "File exceeds 2 MiB"))
          }
          let data = try Data(contentsOf: url)
          guard data.count >= 44, data.prefix(4) == Data("RIFF".utf8),
            data.subdata(in: 8..<12) == Data("WAVE".utf8)
          else { throw aiError(text("请选择有效 WAV 文件", "Choose a valid WAV file")) }
          audio = data
          approveAudio = true
        } catch { self.error = error.localizedDescription }
      }
      .confirmationDialog(
        text("发送音频进行转写", "Transcribe audio"), isPresented: $approveAudio, titleVisibility: .visible
      ) {
        Button(text("转写", "Transcribe")) { Task { await transcribe() } }
        Button(text("取消", "Cancel"), role: .cancel) { audio = nil }
      } message: {
        Text(
          text(
            "将音频发送至 Cloudflare，可能消耗免费额度或产生费用",
            "Sends audio to Cloudflare and can consume quota or incur charges"))
      }
  }
  @MainActor private func loadModels() async {
    busy = true
    defer { busy = false }
    do {
      let data = try await api.request(
        "GET", root + "/models/search",
        query: ["search": search, "page": String(page), "per_page": "15"])
      let json = try JSONSerialization.jsonObject(with: data)
      models =
        (json as? [String: Any])?["result"] as? [[String: Any]] ?? json as? [[String: Any]] ?? []
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func embed() async {
    guard api.allowWrites, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty, text.utf8.count <= 8192 else {
        throw aiError(self.text("文本需为 1 至 8192 字节", "Text must contain 1 to 8192 UTF-8 bytes"))
      }
      let data = try await api.request(
        "POST", root + "/run/@cf/baai/bge-base-en-v1.5",
        body: try JSONSerialization.data(withJSONObject: ["text": [text]]))
      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      let value = json?["result"] as? [String: Any] ?? json ?? [:]
      guard let vectors = value["data"] as? [[Double]], vectors.count == 1, vectors[0].count == 768,
        vectors[0].allSatisfy(\.isFinite)
      else {
        throw aiError(
          self.text("Cloudflare 未返回有效向量", "Cloudflare did not return a valid embedding"))
      }
      result =
        "768 dimensions\n" + vectors[0].map { String(format: "%.6f", $0) }.joined(separator: ", ")
      error = nil
    } catch { self.error = error.localizedDescription }
  }
  @MainActor private func transcribe() async {
    guard api.allowWrites, !busy, let audio else { return }
    busy = true
    defer {
      busy = false
      self.audio = nil
    }
    do {
      let body = try JSONSerialization.data(withJSONObject: ["audio": [UInt8](audio)])
      let data = try await api.request("POST", root + "/run/@cf/openai/whisper", body: body)
      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      let value = json?["result"] as? [String: Any] ?? json ?? [:]
      guard let text = value["text"] as? String else {
        throw aiError(self.text("Cloudflare 未返回转写结果", "Cloudflare did not return a transcript"))
      }
      result = text
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}
private func aiError(_ message: String) -> NSError {
  NSError(domain: "CFDeck.WorkersAI", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

enum UsageMetric {
  case neurons
  case bucket(String)
  case gateway(String)
}
struct UsageCard: View {
  let api: API
  let accountID: String
  let metric: UsageMetric
  @Environment(\.locale) private var locale
  @State private var rows: [(String, String)] = []
  @State private var range = ""
  @State private var error: String?
  @State private var loading = true
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    Section(text("用量", "Usage")) {
      if loading { ProgressView() }
      if let error {
        Text(error).font(.caption).foregroundStyle(.secondary)
        Button(text("重试", "Retry")) { Task { await load() } }
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        LabeledContent(row.0, value: row.1).monospacedDigit()
      }
      if !range.isEmpty { Text(range).font(.caption2).foregroundStyle(.secondary) }
    }.task { await load() }
  }
  @MainActor private func load() async {
    loading = true
    defer { loading = false }
    rows = []
    error = nil
    do {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(secondsFromGMT: 0)!
      let end = Date()
      let start = calendar.startOfDay(for: end)
      let formatter = ISO8601DateFormatter()
      let from = formatter.string(from: start)
      let to = formatter.string(from: end)
      var variables: [String: Any] = ["account": accountID, "from": from, "to": to]
      let query: String
      let field: String
      switch metric {
      case .neurons:
        query =
          "query ($account: string!, $from: Time!, $to: Time!) { viewer { accounts(filter: { accountTag: $account }) { usage: aiInferenceAdaptiveGroups(limit: 1, filter: { datetime_geq: $from, datetime_leq: $to }) { sum { totalNeurons } } } } }"
        field = "usage"
      case .gateway(let id):
        variables["gateway"] = id
        query =
          "query ($account: string!, $gateway: string!, $from: Time!, $to: Time!) { viewer { accounts(filter: { accountTag: $account }) { requests: aiGatewayRequestsAdaptiveGroups(limit: 1, filter: { gateway: $gateway, datetime_geq: $from, datetime_leq: $to }) { count sum { cachedRequests totalTokens } } } } }"
        field = "requests"
      case .bucket(let bucket):
        variables = [
          "accountTag": accountID,
          "startDate": formatter.string(from: end.addingTimeInterval(-7 * 86400)), "endDate": to,
          "bucketName": bucket,
        ]
        query =
          "query ($accountTag: string!, $startDate: Time, $endDate: Time, $bucketName: string) { viewer { accounts(filter: { accountTag: $accountTag }) { r2StorageAdaptiveGroups(limit: 1, filter: { datetime_geq: $startDate, datetime_leq: $endDate, bucketName: $bucketName }, orderBy: [datetime_DESC]) { max { objectCount payloadSize } dimensions { datetime } } } } }"
        field = "r2StorageAdaptiveGroups"
      }
      range = from + " – " + to + " (UTC)"
      let data = try await api.send(
        api.build(
          "POST", "/graphql",
          body: JSONSerialization.data(withJSONObject: ["query": query, "variables": variables]),
          analytics: true))
      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      guard (json?["errors"] as? [Any] ?? []).isEmpty, let root = json?["data"] as? [String: Any],
        let viewer = root["viewer"] as? [String: Any],
        let accounts = viewer["accounts"] as? [[String: Any]], accounts.count == 1,
        let groups = accounts[0][field] as? [[String: Any]], let group = groups.first
      else {
        throw aiError(text("暂无可用统计，请检查分析权限", "No analytics available. Check analytics permissions"))
      }
      func value(_ object: [String: Any], _ key: String) throws -> Double {
        guard let number = object[key] as? NSNumber, number.doubleValue.isFinite,
          number.doubleValue >= 0
        else { throw aiError(text("统计缺少计量字段", "Analytics are missing a measured value")) }
        return number.doubleValue
      }
      switch metric {
      case .neurons:
        let count = try value(group["sum"] as? [String: Any] ?? [:], "totalNeurons")
        rows = [
          (text("今日 Neurons", "Today's neurons"), count.formatted()),
          (
            text("距 10,000 免费额度", "Remaining of 10,000 free neurons"),
            max(0, 10000 - count).formatted()
          ),
        ]
      case .gateway:
        let count = try value(group, "count")
        let sum = group["sum"] as? [String: Any] ?? [:]
        let cached = try value(sum, "cachedRequests")
        let tokens = try value(sum, "totalTokens")
        rows = [
          (text("请求", "Requests"), count.formatted()), ("Tokens", tokens.formatted()),
          (
            text("缓存命中", "Cache hit rate"),
            count > 0 ? (cached / count).formatted(.percent.precision(.fractionLength(1))) : "—"
          ),
        ]
      case .bucket:
        let maxValues = group["max"] as? [String: Any] ?? [:]
        let size = try value(maxValues, "payloadSize")
        let count = try value(maxValues, "objectCount")
        rows = [
          (text("对象", "Objects"), count.formatted()),
          (
            text("有效载荷", "Payload size"),
            ByteCountFormatter.string(
              fromByteCount: Int64(min(size, Double(Int64.max - 1024))), countStyle: .file)
          ),
        ]
        let timestamp = (group["dimensions"] as? [String: Any])?["datetime"] as? String ?? "—"
        range = text("近 7 日最新快照", "Latest snapshot in the past 7 days") + " · " + timestamp + " UTC"
      }
    } catch { self.error = error.localizedDescription }
  }
}
