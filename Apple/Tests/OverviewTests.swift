import XCTest

@testable import CFDeckCore

final class OverviewTests: XCTestCase {
  private var api: API {
    API(accountID: "account", secret: "fixture", allowWrites: false)
  }
  private let now = ISO8601DateFormatter().date(from: "2026-04-03T08:17:32Z")!

  private func traffic(_ rows: JSON) async throws -> TrafficDay {
    var client = api
    client.testReply = { request in
      XCTAssertEqual(request.url?.path, "/client/v4/graphql")
      let body = try JSON(data: XCTUnwrap(request.httpBody))
      XCTAssertEqual(body["variables"]["zone"], "site")
      XCTAssertEqual(body["variables"]["from"], "2026-04-02T08:00:00Z")
      XCTAssertEqual(body["variables"]["to"], "2026-04-03T08:00:00Z")
      XCTAssertTrue(body["query"].string.contains("datetime_lt: $to"))
      let data: JSON = ["data": ["viewer": ["zones": [["traffic": rows]]]]]
      return (try JSONEncoder().encode(data), 200)
    }
    return try await TrafficDay.read(api: client, zoneID: "site", at: now)
  }

  func testHourlyTrafficKeepsGapsAndTotals() async throws {
    let sample: JSON = [
      "count": .number(12), "sum": ["visits": .number(2), "edgeResponseBytes": .number(1_000)],
      "dimensions": ["datetimeHour": "2026-04-02T08:00:00Z"],
    ]
    var last = sample
    last["dimensions"] = ["datetimeHour": "2026-04-03T07:00:00Z"]
    let result = try await traffic([last, sample])
    XCTAssertEqual(result.hours.map(\.id), [0, 23])
    XCTAssertEqual(result.total.requests, 24)
    XCTAssertEqual(result.total.visits, 4)
    XCTAssertEqual(result.total.bytes, 2_000)
    let empty = try await traffic([])
    XCTAssertTrue(empty.hours.isEmpty)

    var invalid = sample
    invalid["count"] = .number(-1)
    for rows: JSON in [.null, [sample, sample], [invalid], [[:]]] {
      do {
        _ = try await traffic(rows)
        XCTFail("Invalid data must not appear as zero traffic")
      } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.unexpected.zh) }
    }
  }

  func testHealthIncludesAllPagesAndExcludesPausedSites() async throws {
    var client = api
    client.testReply = { request in
      let url = try XCTUnwrap(request.url)
      XCTAssertEqual(request.httpMethod, "GET")
      XCTAssertEqual(url.path, "/client/v4/zones")
      let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
        .first { $0.name == "page" }?.value
      let result: JSON =
        page == "1"
        ? [["id": "one", "name": "example.org", "status": "active"]]
        : [["id": "two", "name": "example.net", "status": "active", "paused": .bool(true)]]
      let data: JSON = ["result": result, "result_info": ["total_pages": .number(2)]]
      return (try JSONEncoder().encode(data), 200)
    }
    let rows = try await client.overviewRows(.zones)
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows.filter(\.siteIsActive).count, 1)
  }
}
