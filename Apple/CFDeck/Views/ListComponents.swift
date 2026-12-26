import SwiftUI

struct ListMetricStrip: View {
  let metrics: [(String, String)]
  @Environment(\.dynamicTypeSize) private var type

  @Environment(\.horizontalSizeClass) private var size
  var body: some View {
    let narrow = size == .compact && (metrics.count > 3 || type >= .xxLarge)
    let columns = type.isAccessibilitySize ? 1 : narrow ? 2 : metrics.count
    LazyVGrid(
      columns: Array(
        repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading),
        count: max(1, columns)), spacing: 12
    ) {
      ForEach(metrics.indices, id: \.self) { index in
        let metric = metrics[index]
        VStack(alignment: .leading, spacing: 4) {
          Text(metric.0).font(.caption).foregroundStyle(.secondary)
          Text(metric.1).font(.headline.monospacedDigit()).minimumScaleFactor(0.8)
        }.accessibilityElement(children: .combine)
      }
    }.padding(.vertical, 4)
  }
}

struct ListStatus: View {
  let text: String
  let color: Color
  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
      Text(text).font(.caption.weight(.medium))
    }
  }
}

func listDate(_ raw: String, locale: Locale) -> String {
  if raw.count == 10 { return raw }
  let precise = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
  guard let date = (try? precise.parse(raw)) ?? (try? Date.ISO8601FormatStyle().parse(raw)) else {
    return raw
  }
  return date.formatted(.dateTime.year().month(.twoDigits).day().hour().minute().locale(locale))
}
