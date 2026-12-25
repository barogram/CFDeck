import XCTest

@testable import CFDeckCore

final class WorkersAITests: XCTestCase {
  private var client: API {
    API(accountID: String(repeating: "b", count: 32), secret: "fixture-token", allowWrites: false)
  }

  func testCatalogOmitsBlankSearchAndUsesTotalCount() async throws {
    for keyword in ["", "   \n", "  bge + v1  "] {
      var api = client
      api.testReply = { request in
        XCTAssertEqual(request.httpMethod, "GET")
        let url = try XCTUnwrap(request.url)
        XCTAssertTrue(url.path.hasSuffix("/ai/models/search"))
        let items = try XCTUnwrap(
          URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let searches = items.filter { $0.name == "search" }
        if keyword.trimmed.isEmpty {
          XCTAssertTrue(searches.isEmpty)
        } else {
          XCTAssertEqual(searches.first?.value, "bge + v1")
        }
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "15")
        let page = items.first { $0.name == "page" }?.value
        let models: [JSON] = (0..<15).map { ["name": .string("model-\($0)")] }
        let response: JSON = [
          "result": .array(models), "result_info": ["total_count": .number(30)],
        ]
        XCTAssertTrue(page == "1" || page == "2")
        return (try JSONEncoder().encode(response), 200)
      }
      let first = try await api.aiModels(search: keyword, page: 1)
      let last = try await api.aiModels(search: keyword, page: 2)
      XCTAssertTrue(first.hasNext)
      XCTAssertEqual(last.models.count, 15)
      XCTAssertFalse(last.hasNext)
    }
  }

  private func analytics(_ account: JSON, errors: JSON = .null, status: Int = 200) -> API {
    var api = client
    api.testReply = { request in
      XCTAssertEqual(request.httpMethod, "POST")
      XCTAssertEqual(request.url?.path, "/client/v4/graphql")
      let body = try JSON(data: XCTUnwrap(request.httpBody))
      XCTAssertTrue(body["query"].string.hasPrefix("query "))
      let response: JSON = [
        "data": ["viewer": ["accounts": [account]]], "errors": errors,
      ]
      return (try JSONEncoder().encode(response), status)
    }
    return api
  }

  func testEmptyGroupsAreNotMissingPermissionsOrMeasuredZero() async throws {
    let api = analytics(["usage": [], "requests": [], "r2StorageAdaptiveGroups": []])
    for metric in [UsageMetric.neurons, .gateway("assistant"), .bucket("assets")] {
      let reading = try await metric.read(api: api)
      XCTAssertEqual(reading, .noRecords)
    }
    for count: Decimal in [0, 173.5, 10100] {
      let measured = analytics(["usage": [["sum": ["totalNeurons": .number(count)]]]])
      let reading = try await UsageMetric.neurons.read(api: measured)
      XCTAssertEqual(reading, .neurons(count))
    }
  }

  func testGatewayAndBucketReadings() async throws {
    let stamp = "2026-04-01T00:00:00Z"
    let api = analytics([
      "requests": [
        ["count": .number(6), "sum": ["cachedRequests": .number(3), "totalTokens": .number(120)]]
      ],
      "r2StorageAdaptiveGroups": [
        [
          "max": ["objectCount": .number(10), "payloadSize": .number(4096)],
          "dimensions": ["datetime": .string(stamp)],
        ]
      ],
    ])
    let gateway = try await UsageMetric.gateway("assistant").read(api: api)
    let bucket = try await UsageMetric.bucket("assets").read(api: api)
    XCTAssertEqual(gateway, .gateway(requests: 6, cached: 3, tokens: 120))
    XCTAssertEqual(bucket, .bucket(objects: 10, bytes: 4096, timestamp: stamp))
  }

  func testInvalidAnalyticsDoNotLookEmpty() async throws {
    for account: JSON in [
      [:], ["usage": .null], ["usage": [:]], ["usage": [[:]]],
      ["usage": [["sum": ["totalNeurons": .bool(false)]]]],
      ["usage": [["sum": ["totalNeurons": .number(-1)]]]],
    ] {
      do {
        _ = try await UsageMetric.neurons.read(api: analytics(account))
        XCTFail("Expected invalid analytics to fail")
      } catch let error as DeckError {
        XCTAssertEqual(error.zh, DeckError.unexpected.zh)
      }
    }
  }

  func testGraphQLErrorsTakePrecedenceOverEmptyGroups() async throws {
    for (status, message, expected) in [
      (200, "unknown field fixture-token", "统计查询失败"),
      (200, "account does not have access to the path", "数据集"),
      (403, "not authorized", "授权失败"),
      (429, "rate limited", "过于频繁"),
    ] {
      let api = analytics(["usage": []], errors: [["message": .string(message)]], status: status)
      do {
        _ = try await UsageMetric.neurons.read(api: api)
        XCTFail("Expected a service error")
      } catch let error as DeckError {
        XCTAssertEqual(error.status, status)
        XCTAssertTrue(error.zh.contains(expected))
        XCTAssertFalse(error.zh.contains(client.secret))
      }
    }
  }
}
