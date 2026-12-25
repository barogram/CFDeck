import Charts
import SwiftUI

private enum TrafficMetric: Int, CaseIterable {
  case requests, bytes, visits
  var key: KeyPath<TrafficDay.Hour, Int64> {
    switch self {
    case .requests: return \.requests
    case .bytes: return \.bytes
    case .visits: return \.visits
    }
  }
  var color: Color {
    switch self {
    case .requests: return .blue
    case .bytes: return .indigo
    case .visits: return .teal
    }
  }
  func label(_ l: Locale) -> String {
    switch self {
    case .requests: return l.t("请求量", "Requests")
    case .bytes: return l.t("传输量", "Transfer")
    case .visits: return l.t("访问次数", "Visits")
    }
  }
  func formatted(_ n: Int64) -> String {
    self == .bytes
      ? ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
      : n.formatted()
  }
}

struct TrafficCard: View {
  let api: API
  let sites: [JSON]
  let refreshed: Date
  @Environment(\.locale) private var l
  @Environment(\.dynamicTypeSize) private var type
  @SceneStorage("overview.site") private var chosenID = ""
  @State private var metric = TrafficMetric.requests
  @State private var selected: Double?
  @State private var data: TrafficDay?
  @State private var failure: String?
  @State private var retry = 0
  @State private var loaded: Request?
  private struct Request: Equatable {
    let id: String
    let refreshed: Date
    let retry: Int
  }
  private var site: JSON {
    sites.first { $0["id"].string == chosenID } ?? sites.first(where: \.siteIsActive)
      ?? sites.first ?? .null
  }
  private var request: Request {
    Request(id: site["id"].string, refreshed: refreshed, retry: retry)
  }
  private var index: Int? { selected.map { min(23, max(0, Int($0.rounded()))) } }

  var body: some View {
    let current = request
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Menu {
          Picker(
            l.t("域名", "Domain"),
            selection: Binding(
              get: { current.id }, set: { chosenID = $0 }
            )
          ) {
            ForEach(sites, id: \.self) { row in
              Text(row["name"].string).tag(row["id"].string)
            }
          }
        } label: {
          HStack(spacing: 7) {
            Image(systemName: "globe").foregroundStyle(.blue)
            Text(site["name"].string).font(.headline).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
          }
          .frame(minHeight: 32).contentShape(.rect)
        }
        .buttonStyle(.plain).menuIndicator(.hidden).accessibilityIdentifier("trafficSite")
        Spacer(minLength: 6)
        if let index, let data {
          Button {
            selected = nil
          } label: {
            HStack(spacing: 5) {
              Text(data.start.addingTimeInterval(Double(index) * 3600), style: .time)
              Image(systemName: "xmark.circle.fill")
            }
          }.font(.caption).accessibilityLabel(l.t("显示全天", "Show full day"))
        } else {
          Text(l.t("近 24 小时", "Last 24 hours")).font(.caption).foregroundStyle(.secondary)
        }
      }
      if loaded != current {
        ProgressView().frame(maxWidth: .infinity, minHeight: 168, maxHeight: .infinity)
      } else if let failure {
        VStack(spacing: 12) {
          Text(failure).font(.footnote).foregroundStyle(.secondary)
          Button(l.t("重试", "Retry")) { retry += 1 }.buttonStyle(.bordered)
        }.frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
      } else if let data, !data.hours.isEmpty {
        let reading = index == nil ? data.total : data.hours.first { $0.id == index }
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
          : AnyLayout(HStackLayout(spacing: 6))
        layout {
          ForEach(TrafficMetric.allCases, id: \.rawValue) { field in
            metricButton(field, hour: reading)
          }
        }
        graph(data).id(metric)
      } else {
        Label(
          l.t("这段时间没有 HTTP 流量记录", "No HTTP traffic recorded in this period"),
          systemImage: "chart.bar.xaxis"
        )
        .foregroundStyle(.secondary).font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 90, maxHeight: .infinity)
      }
    }
    .dashboardPanel()
    .task(id: current) {
      guard loaded != current else { return }
      selected = nil
      do {
        let result = try await TrafficDay.read(api: api, zoneID: current.id, at: current.refreshed)
        guard !Task.isCancelled, request == current else { return }
        data = result
        failure = nil
      } catch {
        guard !Task.isCancelled, request == current else { return }
        data = nil
        failure = error.localizedDescription
      }
      loaded = current
    }
  }

  private func metricButton(_ field: TrafficMetric, hour: TrafficDay.Hour?) -> some View {
    let active = field == metric
    return Button {
      metric = field
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          if active { Circle().fill(field.color).frame(width: 7, height: 7) }
          Text(field.label(l)).font(.subheadline.weight(.medium)).foregroundStyle(
            active ? field.color : Color.secondary)
        }
        Text(hour.map { field.formatted($0[keyPath: field.key]) } ?? "—")
          .font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
          .contentTransition(.numericText())
      }
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .contentShape(.rect)
    }
    .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    .accessibilityIdentifier("trafficMetric\(field.rawValue)")
  }

  private func graph(_ data: TrafficDay) -> some View {
    let field = metric
    let ticks = [0.0, 8, 16, 23]
    return Chart {
      ForEach(data.hours) { hour in
        let time = data.start.addingTimeInterval(Double(hour.id) * 3600)
        let value = hour[keyPath: field.key]
        RectangleMark(
          xStart: .value("Hour", Double(hour.id) - 0.36),
          xEnd: .value("Hour", Double(hour.id) + 0.36),
          yStart: .value(field.label(l), 0.0), yEnd: .value(field.label(l), Double(value))
        )
        .cornerRadius(4)
        .foregroundStyle(
          LinearGradient(
            colors: [field.color, field.color.opacity(0.55)],
            startPoint: .top, endPoint: .bottom)
        )
        .opacity(index == nil || index == hour.id ? 1 : 0.35)
        .accessibilityLabel(Text(time, style: .time))
        .accessibilityValue(Text(field.formatted(value)))
      }
      if let index {
        RuleMark(x: .value("Hour", Double(index))).foregroundStyle(.secondary.opacity(0.45))
      }
    }
    .chartXSelection(value: $selected)
    .chartXScale(domain: -0.5...23.5)
    .chartXAxis {
      AxisMarks(values: ticks) { tick in
        if let offset = tick.as(Double.self) {
          let time = data.start.addingTimeInterval(offset * 3600)
          AxisValueLabel(anchor: offset == 0 ? .topLeading : offset == 23 ? .topTrailing : .top) {
            Text(
              String(
                format: "%02d:%02d", Calendar.current.component(.hour, from: time),
                Calendar.current.component(.minute, from: time))
            )
            .font(.caption2.monospacedDigit())
          }
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { tick in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
        if let n = tick.as(Double.self), n >= 0, n.rounded() == n, n < Double(Int64.max) {
          AxisValueLabel {
            Text(
              field == .bytes
                ? field.formatted(Int64(n)) : n.formatted(.number.notation(.compactName))
            )
            .font(.caption2.monospacedDigit())
          }
        }
      }
    }
    .frame(minHeight: 135, idealHeight: 156, maxHeight: .infinity)
  }
}
