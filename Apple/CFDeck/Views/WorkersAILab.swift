import SwiftUI
import UniformTypeIdentifiers

struct WorkersAILab: View {
  let api: API
  @Environment(\.locale) private var locale
  @State private var catalog: AIModelPage?
  @State private var catalogError: String?
  @State private var loadingCatalog = false
  @State private var submittedSearch = ""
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
  private var root: String { api.root + "/ai" }
  private func text(_ zh: String, _ en: String) -> String {
    locale.identifier.hasPrefix("en") ? en : zh
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: api)
      UsageCard(api: api, metric: .neurons)
      if let error { Section { Text(error).foregroundStyle(.red) } }
      Section("BGE · bge-base-en-v1.5") {
        TextField(text("需要生成向量的文本", "Text to embed"), text: $input, axis: .vertical).lineLimit(
          3...8)
        WriteButton(api: api, title: text("生成向量…", "Generate embedding…"), icon: "waveform") {
          approveEmbed = true
        }.disabled(
          busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      Section("Whisper") {
        WriteButton(api: api, title: text("选择 WAV 文件…", "Choose WAV file…"), icon: "waveform") {
          audioImport = true
        }.disabled(busy)
        Text(text("WAV 格式，最大 2 MiB", "WAV format, up to 2 MiB")).font(.caption).foregroundStyle(
          .secondary)
      }
      if !result.isEmpty {
        Section(text("结果", "Result")) {
          Text(result).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        }
      }
      modelCatalog
    }.navigationTitle("Workers AI")
      .navigationSubtitle(text("用量与模型调试", "Usage and model tests"))
      .overlay { if busy { ProgressView() } }
      .task { if catalog == nil { await loadModels(search: submittedSearch, page: page) } }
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
        Task {
          busy = true
          defer { busy = false }
          do {
            audio = try await Self.readAudio(response.get())
            approveAudio = true
          } catch { self.error = error.localizedDescription }
        }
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
  private var modelCatalog: some View {
    Section(text("模型目录", "Model catalog")) {
      HStack(spacing: 12) {
        TextField(text("搜索模型", "Search models"), text: $search)
          .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
          .onSubmit { searchModels() }
        Button(text("搜索", "Search")) { searchModels() }.disabled(loadingCatalog)
          .buttonStyle(.borderless)
      }
      if loadingCatalog {
        ProgressView()
      } else if let catalogError {
        Text(catalogError).foregroundStyle(.secondary)
        Button(text("重试", "Retry")) {
          Task { await loadModels(search: submittedSearch, page: page) }
        }
      } else if let catalog {
        ListMetricStrip(metrics: [
          (text("本页模型", "Models on this page"), catalog.models.count.formatted()),
          (text("页码", "Page"), page.formatted()),
        ])
        if catalog.models.isEmpty {
          Text(text("未找到模型", "No models found")).foregroundStyle(.secondary)
        }
        ForEach(catalog.models, id: \.name) { model in
          VStack(alignment: .leading) {
            Text(model.name).font(.subheadline.weight(.medium)).lineLimit(2).textSelection(.enabled)
            if let description = model.description {
              Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
          }
        }
        if page > 1 || catalog.hasNext {
          HStack {
            Button(text("上一页", "Previous")) {
              Task { await loadModels(search: submittedSearch, page: page - 1) }
            }.disabled(page <= 1)
            Spacer()
            Text(String(page)).monospacedDigit()
            Spacer()
            Button(text("下一页", "Next")) {
              Task { await loadModels(search: submittedSearch, page: page + 1) }
            }.disabled(!catalog.hasNext)
          }.buttonStyle(.borderless)
        }
      }
    }
  }

  private func searchModels() {
    Task { await loadModels(search: search, page: 1) }
  }

  @MainActor private func loadModels(search: String, page: Int) async {
    guard !loadingCatalog, page > 0 else { return }
    loadingCatalog = true
    defer { loadingCatalog = false }
    submittedSearch = search
    self.page = page
    catalogError = nil
    catalog = nil
    do {
      catalog = try await api.aiModels(search: search, page: page)
    } catch {
      if !Task.isCancelled { catalogError = error.localizedDescription }
    }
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
  nonisolated private static func readAudio(_ url: URL) async throws -> Data {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let limit = 2 * 1024 * 1024
    let data = try handle.read(upToCount: limit + 1) ?? Data()
    guard data.count <= limit else { throw DeckError("文件超过 2 MiB", "File exceeds 2 MiB") }
    guard data.count >= 44, data.prefix(4) == Data("RIFF".utf8),
      data.subdata(in: 8..<12) == Data("WAVE".utf8)
    else { throw DeckError("请选择有效 WAV 文件", "Choose a valid WAV file") }
    return data
  }

  nonisolated private static func audioBody(_ data: Data) async throws -> Data {
    try JSONEncoder().encode(["audio": [UInt8](data)])
  }

  @MainActor private func transcribe() async {
    guard api.allowWrites, !busy, let audio else { return }
    busy = true
    defer {
      busy = false
      self.audio = nil
    }
    do {
      let body = try await Self.audioBody(audio)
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

struct UsageCard: View {
  let api: API
  let metric: UsageMetric
  @Environment(\.locale) private var locale
  @State private var reading: UsageReading?
  @State private var error: String?
  @State private var refreshID = UUID()

  private var title: String {
    switch metric {
    case .neurons: return locale.t("Workers AI 用量", "Workers AI usage")
    case .gateway: return locale.t("网关请求", "Gateway requests")
    case .bucket: return locale.t("存储用量", "Storage usage")
    }
  }

  private var emptyMessage: String {
    switch metric {
    case .neurons: return locale.t("今日暂无 Workers AI 用量记录", "No Workers AI usage recorded today")
    case .gateway: return locale.t("今日暂无网关请求记录", "No gateway requests recorded today")
    case .bucket: return locale.t("近 7 天暂无存储快照", "No storage snapshots in the past 7 days")
    }
  }

  var body: some View {
    Section {
      if let error {
        Text(error).font(.footnote).foregroundStyle(.secondary)
        Button(locale.t("重试", "Retry")) { refreshID = UUID() }
      } else if let reading {
        values(reading).monospacedDigit()
      } else {
        ProgressView()
      }
    } header: {
      HStack {
        Text(title)
        Spacer()
        if reading != nil {
          Button(locale.t("刷新用量", "Refresh usage"), systemImage: "arrow.clockwise") {
            refreshID = UUID()
          }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
      }
    } footer: {
      if reading != nil {
        switch metric {
        case .neurons:
          Text(locale.t("每天 00:00 UTC 重置免费额度", "Free allowance resets at 00:00 UTC daily"))
        case .gateway: Text(locale.t("自今日 00:00 UTC 起", "Since 00:00 UTC today"))
        case .bucket: EmptyView()
        }
      }
    }.task(id: refreshID) {
      error = nil
      reading = nil
      do {
        let result = try await metric.read(api: api)
        if !Task.isCancelled { reading = result }
      } catch {
        if !Task.isCancelled { self.error = error.localizedDescription }
      }
    }
  }

  @ViewBuilder private func values(_ reading: UsageReading) -> some View {
    switch reading {
    case .noRecords:
      Text(emptyMessage).foregroundStyle(.secondary)
    case .neurons(let count):
      LabeledContent(locale.t("今日 Neurons", "Today's neurons"), value: count.formatted())
      LabeledContent(
        locale.t("剩余免费额度", "Free neurons remaining"), value: max(0, 10000 - count).formatted())
    case .gateway(let requests, let cached, let tokens):
      LabeledContent(locale.t("请求", "Requests"), value: requests.formatted())
      LabeledContent("Tokens", value: tokens.formatted())
      LabeledContent(
        locale.t("缓存命中率", "Cache hit rate"),
        value: requests > 0
          ? (cached / requests).formatted(.percent.precision(.fractionLength(1))) : "—")
    case .bucket(let objects, let bytes, let timestamp):
      LabeledContent(locale.t("对象", "Objects"), value: objects.formatted())
      LabeledContent(
        locale.t("有效载荷", "Payload size"),
        value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
      if !timestamp.isEmpty {
        Text(locale.t("近 7 日最新快照", "Latest snapshot in the past 7 days") + " · " + timestamp)
          .font(.caption2).foregroundStyle(.secondary)
      }
    }
  }
}
