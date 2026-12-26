import SwiftUI

struct DomainSearchView: View {
  let api: API
  @Environment(\.locale) private var locale
  @State private var mode = Mode.suggestions
  @State private var input = ""
  @State private var results: [DomainDiscovery.Result] = []
  @State private var checked: [String: Checked] = [:]
  @State private var searched = false
  @State private var busy = false
  @State private var failure: String?
  @State private var lastName: String?
  @State private var request: Task<Void, Never>?

  private enum Mode: String, CaseIterable {
    case suggestions, check
  }
  private struct Checked {
    let result: DomainDiscovery.Result
    let at: Date
  }
  private var service: DomainDiscovery { DomainDiscovery(api: api) }
  private var english: Bool { locale.language.languageCode?.identifier == "en" }
  private func t(_ zh: String, _ en: String) -> String { english ? en : zh }

  var body: some View {
    List {
      Section {
        Picker(t("查询方式", "Lookup mode"), selection: $mode) {
          Text(t("关键词建议", "Suggestions")).tag(Mode.suggestions)
          Text(t("完整域名", "Exact domain")).tag(Mode.check)
        }.pickerStyle(.segmented).accessibilityIdentifier("domainSearchMode")
        HStack(spacing: 12) {
          TextField(
            mode == .suggestions ? t("关键词或域名", "Keyword or domain") : "example.com",
            text: $input
          )
          .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
          .accessibilityIdentifier("domainSearchInput")
          .onSubmit { start() }
          Button(mode == .suggestions ? t("搜索", "Search") : t("查询", "Check")) { start() }
            .buttonStyle(.borderedProminent)
            .disabled(input.trimmed.isEmpty)
            .accessibilityIdentifier("domainSearchSubmit")
        }
      } footer: {
        Text(
          mode == .suggestions
            ? t(
              "建议来自缓存，选择域名后可核验当前状态与价格",
              "Suggestions use cached data. Check a domain for current status and pricing.")
            : t(
              "查询结果以注册局当前状态为准，价格可能变化",
              "Checks the registry directly. Availability and prices can change."))
      }.disabled(busy)

      if busy { ProgressView().frame(maxWidth: .infinity) }
      if let failure {
        Section {
          Text(failure).font(.callout).foregroundStyle(.red)
          Button(t("重试", "Retry")) { start(name: lastName) }.disabled(busy)
        }
      }
      if searched && results.isEmpty && !busy && failure == nil {
        ContentUnavailableView(
          t("没有匹配的域名", "No matching domains"), systemImage: "globe",
          description: Text(t("换个关键词，或输入完整域名查询", "Try another keyword or check a full domain.")))
      }
      ForEach(results) { original in
        let current = checked[original.name]
        let row = current?.result ?? original
        Section {
          HStack(alignment: .firstTextBaseline) {
            Text(row.name).font(.headline).textSelection(.enabled)
            Spacer(minLength: 8)
            Text(status(row, authoritative: current != nil))
              .font(.caption.weight(.medium))
              .foregroundStyle(current != nil && row.registrable ? Color.green : Color.secondary)
          }
          if let explanation = row.explanation(english: english) {
            Text(explanation).font(.caption).foregroundStyle(.secondary)
          }
          if let price = row.price {
            HStack(spacing: 24) {
              priceLabel(t("首年", "First year"), price.formatted(price.registration, locale: locale))
              priceLabel(
                t("续费 / 年", "Renewal / year"), price.formatted(price.renewal, locale: locale))
            }
          } else {
            Text(t("未提供报价", "No price returned")).font(.caption).foregroundStyle(.secondary)
          }
          HStack {
            if let current {
              Text(current.at, style: .time).font(.caption.monospacedDigit()).foregroundStyle(
                .secondary)
            }
            Spacer()
            Button(current == nil ? t("核验当前状态", "Check now") : t("重新核验", "Check again")) {
              start(name: row.name)
            }.disabled(busy).accessibilityIdentifier("domainCheck-" + row.name)
          }
        }
      }
      if let dashboard = service.dashboard {
        Section {
          Link(destination: dashboard) {
            Label(
              t("在 Cloudflare 注册域名", "Register on Cloudflare"), systemImage: "arrow.up.right.square"
            )
          }.accessibilityIdentifier("domainRegistrationDashboard")
        } footer: {
          Text(t("注册与付款在 Cloudflare 完成", "Registration and payment take place on Cloudflare."))
        }
      }
    }
    .navigationTitle(t("查找域名", "Find a domain"))
    .navigationSubtitle(t("可注册状态、首年价格与续费价格", "Availability, first-year and renewal prices"))
    .onChange(of: input) { _, _ in reset() }
    .onChange(of: mode) { _, _ in reset() }
    .onDisappear { request?.cancel() }
  }

  private func priceLabel(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.subheadline.monospacedDigit())
    }
  }

  private func status(_ row: DomainDiscovery.Result, authoritative: Bool) -> String {
    if authoritative {
      return row.registrable ? t("可注册", "Available") : t("无法通过 API 注册", "Unavailable via API")
    }
    return row.registrable ? t("待核验", "Check availability") : t("可能不可注册", "Appears unavailable")
  }

  private func reset() {
    results = []
    checked = [:]
    searched = false
    failure = nil
    lastName = nil
  }

  private func start(name: String? = nil) {
    guard !busy, name != nil || !input.trimmed.isEmpty else { return }
    busy = true
    failure = nil
    lastName = name
    request = Task { await lookup(name: name) }
  }

  @MainActor private func lookup(name: String?) async {
    defer { busy = false }
    do {
      if let name {
        let result = try await service.check(name)
        checked[name] = Checked(result: result, at: Date())
      } else if mode == .suggestions {
        results = try await service.search(input)
        checked = [:]
        searched = true
      } else {
        let result = try await service.check(input)
        results = [result]
        checked = [result.name: Checked(result: result, at: Date())]
        searched = true
      }
    } catch {
      if !Task.isCancelled { failure = error.localizedDescription }
    }
  }
}
