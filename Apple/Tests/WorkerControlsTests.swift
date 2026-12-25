import XCTest

@testable import CFDeckCore

final class WorkerControlsTests: XCTestCase {
  func testUnsetSettingsAreNotReplacedWhenOnlyTagsChange() throws {
    let patch = try WorkerControls.settingsBody(
      expected: [:], logpush: false, tags: "notes", observability: false)
    XCTAssertEqual(patch, ["tags": ["notes"]])
  }

  private let script = "/accounts/fixture/workers/scripts/scheduler"
  private func api(writes: Bool = true, store: WorkerFixture) -> API {
    var value = API(accountID: "fixture", secret: "local-fixture", allowWrites: writes)
    value.testReply = { request in try await store.reply(request) }
    return value
  }

  func testScheduleBodyValidationAndRemoval() throws {
    XCTAssertEqual(try WorkerControls.scheduleBody([]), .array([]))
    XCTAssertEqual(
      try WorkerControls.scheduleBody(["  */30 * * * *  "]), [["cron": "*/30 * * * *"]])
    for invalid in [["* * * *"], ["* * * * *", "* * * * *"], ["* * * * * ;"]] {
      XCTAssertThrowsError(try WorkerControls.scheduleBody(invalid))
    }
  }

  func testSchedulesLifecycleAndStaleSnapshot() async throws {
    let fixture = WorkerFixture()
    let controls = WorkerControls(api: api(store: fixture), script: script)
    let empty = try await controls.schedules()
    try await controls.saveSchedules(expected: empty, expressions: ["*/15 * * * *"])
    let saved = try await controls.schedules()
    XCTAssertEqual(saved.items.first?["cron"], "*/15 * * * *")
    do {
      try await controls.saveSchedules(expected: empty, expressions: ["0 3 * * *"])
      XCTFail("Stale snapshot should fail")
    } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.conflict.zh) }
    try await controls.saveSchedules(expected: saved, expressions: [])
    let removed = try await controls.schedules()
    XCTAssertEqual(removed, [])
    let writes = await fixture.writes
    XCTAssertEqual(writes, 2)
  }

  func testReadOnlyBlocksEveryMutationBeforeNetwork() async throws {
    let fixture = WorkerFixture()
    let controls = WorkerControls(api: api(writes: false, store: fixture), script: script)
    for operation in 0..<4 {
      do {
        switch operation {
        case 0: try await controls.saveSchedules(expected: [], expressions: [])
        case 1: try await controls.saveSubdomain(expected: [:], enabled: true, previews: false)
        case 2: try await controls.saveSettings(expected: [:], body: ["logpush": .bool(true)])
        default: try await controls.deploy(expected: [:], body: [:])
        }
        XCTFail("Read-only mutation should fail")
      } catch let error as DeckError { XCTAssertEqual(error.zh, DeckError.denied.zh) }
    }
    let requests = await fixture.requests
    XCTAssertEqual(requests, 0)
  }

  func testSubdomainAndMinimalSettingsUpdate() async throws {
    let fixture = WorkerFixture()
    let controls = WorkerControls(api: api(store: fixture), script: script)
    let before = try await controls.subdomain()
    try await controls.saveSubdomain(expected: before, enabled: true, previews: true)
    let actual = try await controls.subdomain()
    XCTAssertEqual(actual["previews_enabled"], .bool(true))
    let settings = try await controls.settings()
    let body = try WorkerControls.settingsBody(expected: settings, logpush: true, tags: "ops\nedge")
    XCTAssertEqual(Set(body.fields.keys), Set(["logpush", "tags"]))
    XCTAssertNil(body.fields["bindings"])
    XCTAssertNil(body.fields["observability"])
    try await controls.saveSettings(expected: settings, body: body)
    let reread = try await controls.settings()
    XCTAssertEqual(reread["logpush"], .bool(true))
    XCTAssertEqual(reread["observability"], settings["observability"])
    XCTAssertEqual(reread["tail_consumers"], settings["tail_consumers"])
    let original: JSON = [
      "logpush": .bool(false), "tags": [],
      "observability": [
        "enabled": .bool(true), "head_sampling_rate": .number(0.1),
        "logs": ["enabled": .bool(true), "invocation_logs": .bool(true)],
      ],
    ]
    let changed = try WorkerControls.settingsBody(
      expected: original, logpush: false, tags: "", observability: false)
    XCTAssertEqual(changed["observability"]["logs"], original["observability"]["logs"])
    XCTAssertEqual(changed["observability"]["head_sampling_rate"], .number(0.1))
    XCTAssertEqual(changed["observability"]["enabled"], .bool(false))
    XCTAssertThrowsError(
      try WorkerControls.settingsBody(expected: settings, logpush: false, tags: "ops\nops"))
  }

  func testTrafficPayloadTotalsAndDistinctVersions() throws {
    let first = "11111111-1111-4111-8111-111111111111"
    let second = "22222222-2222-4222-8222-222222222222"
    let body = try WorkerControls.trafficBody(
      first: first, second: second, percentage: 15, message: "Canary")
    XCTAssertEqual(body["versions"].items.map { $0["percentage"] }, [.number(15), .number(85)])
    XCTAssertEqual(body["strategy"], "percentage")
    XCTAssertThrowsError(
      try WorkerControls.trafficBody(first: first, second: first, percentage: 10, message: ""))
    XCTAssertThrowsError(
      try WorkerControls.trafficBody(first: first, second: second, percentage: 100, message: ""))
  }
}

private actor WorkerFixture {
  var requests = 0
  var writes = 0
  private var schedules: JSON = []
  private var subdomain: JSON = ["enabled": .bool(false), "previews_enabled": .bool(false)]
  private var settings: JSON = [
    "logpush": .bool(false), "tags": [], "observability": ["enabled": .bool(true)],
    "tail_consumers": [["service": "audit"]],
  ]
  func reply(_ request: URLRequest) throws -> (Data, Int) {
    requests += 1
    let path = try XCTUnwrap(request.url?.path)
    let isWrite = request.httpMethod != "GET"
    if isWrite { writes += 1 }
    let body = try request.httpBody.map { try JSON(data: $0) }
    let result: JSON
    if path.hasSuffix("/schedules") {
      if let body { schedules = body }
      result = ["schedules": schedules]
    } else if path.hasSuffix("/subdomain") {
      if let body { subdomain = body }
      result = subdomain
    } else if path.hasSuffix("/script-settings") {
      if let body { for (key, value) in body.fields { settings[key] = value } }
      result = settings
    } else {
      throw DeckError.unexpected
    }
    let response: JSON = ["success": .bool(true), "result": result]
    return (try JSONEncoder().encode(response), 200)
  }
}
