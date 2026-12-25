import Foundation

struct AIModelPage {
  struct Model: Decodable {
    let name: String
    let description: String?
  }
  let models: [Model]
  let hasNext: Bool
}

extension API {
  func aiModels(search: String, page: Int) async throws -> AIModelPage {
    struct Response: Decodable {
      struct Info: Decodable { let totalCount: Int? }
      let result: [AIModelPage.Model]
      let resultInfo: Info?
    }
    let limit = 15
    var query = ["page": String(page), "per_page": String(limit)]
    // Cloudflare 会把空的 search= 解析成 null 并返回 7001。浏览目录时必须省略该参数。
    if !search.trimmed.isEmpty { query["search"] = search.trimmed }
    let data = try await request("GET", root + "/ai/models/search", query: query)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let response = try? decoder.decode(Response.self, from: data) else {
      throw DeckError.unexpected
    }
    let hasNext =
      response.resultInfo?.totalCount.map { page * limit < $0 }
      ?? (response.result.count == limit)
    return AIModelPage(models: response.result, hasNext: hasNext)
  }
}

enum UsageReading: Equatable {
  case noRecords
  case neurons(Decimal)
  case gateway(requests: Decimal, cached: Decimal, tokens: Decimal)
  case bucket(objects: Decimal, bytes: Int64, timestamp: String)
}

enum UsageMetric {
  case neurons
  case bucket(String)
  case gateway(String)

  func read(api: API, at end: Date = Date()) async throws -> UsageReading {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let formatter = ISO8601DateFormatter()
    let to = formatter.string(from: end)
    var variables: JSON = [
      "account": .string(api.accountID),
      "from": .string(formatter.string(from: calendar.startOfDay(for: end))), "to": .string(to),
    ]
    let query: String
    let field: String
    switch self {
    case .neurons:
      query = """
        query ($account: string!, $from: Time!, $to: Time!) {
          viewer { accounts(filter: { accountTag: $account }) {
            usage: aiInferenceAdaptiveGroups(limit: 1,
              filter: { datetime_geq: $from, datetime_leq: $to }) { sum { totalNeurons } }
          } }
        }
        """
      field = "usage"
    case .gateway(let id):
      variables["gateway"] = .string(id)
      query = """
        query ($account: string!, $gateway: string!, $from: Time!, $to: Time!) {
          viewer { accounts(filter: { accountTag: $account }) {
            requests: aiGatewayRequestsAdaptiveGroups(limit: 1,
              filter: { gateway: $gateway, datetime_geq: $from, datetime_leq: $to }) {
              count sum { cachedRequests totalTokens }
            }
          } }
        }
        """
      field = "requests"
    case .bucket(let bucket):
      variables = [
        "accountTag": .string(api.accountID), "bucketName": .string(bucket),
        "startDate": .string(formatter.string(from: end.addingTimeInterval(-7 * 86400))),
        "endDate": .string(to),
      ]
      query = """
        query ($accountTag: string!, $startDate: Time, $endDate: Time, $bucketName: string) {
          viewer { accounts(filter: { accountTag: $accountTag }) {
            r2StorageAdaptiveGroups(limit: 1,
              filter: { datetime_geq: $startDate, datetime_leq: $endDate, bucketName: $bucketName },
              orderBy: [datetime_DESC]) { max { objectCount payloadSize } dimensions { datetime } }
          } }
        }
        """
      field = "r2StorageAdaptiveGroups"
    }
    let account = try await api.analytics(query, variables: variables)
    // 仅空数组代表没有记录。字段缺失、null 或畸形响应不能据此推算额度。
    guard case .array(let groups) = account[field] else { throw DeckError.unexpected }
    guard let group = groups.first else { return .noRecords }
    func measured(_ field: JSON) throws -> Decimal {
      guard case .number(let number) = field, number >= 0 else { throw DeckError.unexpected }
      return number
    }
    switch self {
    case .neurons:
      return .neurons(try measured(group["sum"]["totalNeurons"]))
    case .gateway:
      return .gateway(
        requests: try measured(group["count"]),
        cached: try measured(group["sum"]["cachedRequests"]),
        tokens: try measured(group["sum"]["totalTokens"]))
    case .bucket:
      let size = try measured(group["max"]["payloadSize"])
      guard size <= Decimal(Int64.max) else { throw DeckError.unexpected }
      return .bucket(
        objects: try measured(group["max"]["objectCount"]),
        bytes: NSDecimalNumber(decimal: size).int64Value,
        timestamp: group["dimensions"]["datetime"].string)
    }
  }
}
