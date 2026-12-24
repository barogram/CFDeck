import XCTest

@testable import CFDeckCore

final class ServiceTests: XCTestCase {
  let accountID = String(repeating: "1", count: 32)
  var api: API { API(accountID: accountID, secret: "fixture-secret", allowWrites: false) }
  func testCloudflareRequestScopeAndEncoding() throws {
    let request = try api.build(
      "GET", "/zones", query: ["search": "blog+docs", "account.id": "foreign"])
    let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
    XCTAssertEqual(items.first { $0.name == "account.id" }?.value, accountID)
    XCTAssertTrue(request.url!.absoluteString.contains("blog%2Bdocs"))
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-secret")
    XCTAssertNil(request.httpBody)
  }
  func testReadOnlyBlocksMutationAndAllowsAnalyticsRead() throws {
    for method in ["POST", "PUT", "PATCH", "DELETE"] {
      XCTAssertThrowsError(try api.build(method, "/zones/fixture/dns_records"))
    }
    XCTAssertNoThrow(try api.build("POST", "/graphql", analytics: true))
    XCTAssertThrowsError(try api.build("POST", "/arbitrary", analytics: true))
  }
  func testUnsafePathsAndHeaderInjectionRejected() {
    for path in [
      "//evil.test/", "/zones/../accounts", "/zones/%2e%2e/accounts", "/zones?secret=1",
      "/zones#token",
    ] {
      XCTAssertThrowsError(try api.build("GET", path), path)
    }
    let injected = API(accountID: accountID, secret: "x\r\nAuthorization: bad", allowWrites: true)
    XCTAssertThrowsError(try injected.build("GET", "/zones"))
  }
  func testProxyValidation() throws {
    XCTAssertNoThrow(try API.configuration("http://127.0.0.1:8080"))
    XCTAssertNoThrow(try API.configuration("socks5://127.0.0.1:1080"))
    for invalid in [
      "https://127.0.0.1:443", "http://user:pass@host:80", "http://host:0", "http://host:8080/path",
      "socks5://host",
    ] {
      XCTAssertThrowsError(try API.configuration(invalid))
    }
    let config = try API.configuration("")
    XCTAssertFalse(config.httpShouldSetCookies)
    XCTAssertNil(config.urlCache)
    XCTAssertNil(config.urlCredentialStorage)
  }
  func testResponseValidationAndCredentialRedaction() throws {
    let raw = Data(
      "{\"success\":false,\"errors\":[{\"code\":123,\"message\":\"failure fixture-secret\"}]}".utf8)
    XCTAssertThrowsError(try api.validate(raw, status: 400)) { error in
      XCTAssertEqual((error as? DeckError)?.status, 400)
      XCTAssertFalse(error.localizedDescription.contains("fixture-secret"))
    }
    for status in [401, 403, 429] {
      XCTAssertThrowsError(try api.validate(Data("{}".utf8), status: status)) { error in
        XCTAssertEqual((error as? DeckError)?.status, status)
      }
    }
    let success = Data("{\"success\":true,\"result\":[]}".utf8)
    XCTAssertEqual(try api.validate(success, status: 200), success)
    XCTAssertThrowsError(try api.validate(raw, status: 200))
  }
  func testResendUsesPurposeSpecificKeys() throws {
    let c = Connection(secret: "send", observe: "read", schedule: "scheduled")
    let resend = API(
      accountID: accountID, secret: "send", allowWrites: true, base: "https://api.resend.com",
      connection: c)
    XCTAssertEqual(
      try resend.build("GET", "/logs", purpose: "observe").value(
        forHTTPHeaderField: "Authorization"), "Bearer read")
    XCTAssertEqual(
      try resend.build("PATCH", "/emails/id", purpose: "schedule").value(
        forHTTPHeaderField: "Authorization"), "Bearer scheduled")
  }
  func testResponseErrorsRedactAllConfiguredIntegrationKeys() {
    let c = Connection(
      secret: "send-fixture", observe: "observe-fixture", schedule: "schedule-fixture")
    let resend = API(
      accountID: accountID, secret: c.secret, allowWrites: true, base: "https://api.resend.com",
      connection: c)
    let body = Data("{\"message\":\"observe-fixture schedule-fixture send-fixture\"}".utf8)
    XCTAssertThrowsError(try resend.validate(body, status: 400)) { error in
      for key in [c.secret, c.observe, c.schedule] {
        XCTAssertFalse(
          error.localizedDescription.contains(key),
          "A configured credential must not appear in errors")
      }
    }
  }
  func testJSONLosslessScalarRoundtripAndRecursiveRedaction() throws {
    let value = try JSON(
      data: Data(
        "{\"exact\":1234567890123456789,\"token\":\"secret\",\"nested\":[{\"password\":\"hidden\"}],\"tokens_in\":32}"
          .utf8))
    XCTAssertEqual(try JSON(data: JSONEncoder().encode(value)), value)
    XCTAssertEqual(value["exact"].string, "1234567890123456789")
    XCTAssertEqual(value.redacted["token"].string, "••••")
    XCTAssertEqual(value.redacted["nested"].items.first?["password"].string, "••••")
    XCTAssertEqual(value.redacted["tokens_in"].string, "32")
  }
  func testOffsetAndCursorResourcePages() throws {
    let zones = Endpoint(.zones, api: api)
    let page = try zones.decodePage(
      Data(
        "{\"result\":[{\"id\":\"z\",\"name\":\"example.com\"}],\"result_info\":{\"page\":1,\"total_pages\":2,\"total_count\":26,\"per_page\":25}}"
          .utf8), number: 1)
    XCTAssertEqual(page.rows.count, 1)
    XCTAssertTrue(page.more)
    XCTAssertEqual(page.total, 26)
    let last = try zones.decodePage(
      Data("{\"result\":[],\"result_info\":{\"total_pages\":2}}".utf8), number: 2)
    XCTAssertFalse(last.more)
    let buckets = Endpoint(.buckets, api: api)
    let cursor = try buckets.decodePage(
      Data(
        "{\"result\":{\"buckets\":[{\"name\":\"photos\"}]},\"result_info\":{\"cursor\":\"next+opaque\"}}"
          .utf8), number: 1)
    XCTAssertEqual(cursor.cursor, "next+opaque")
    XCTAssertTrue(cursor.more)
    XCTAssertEqual(Resource.buckets.identifier(cursor.rows[0]), "photos")
    XCTAssertThrowsError(try zones.decodePage(Data("{\"result\":{}}".utf8), number: 1))
  }
  func testResourcePathsEscapeIdentifiers() throws {
    let endpoint = Endpoint(.pages, api: api)
    XCTAssertTrue(try endpoint.itemPath(["name": "a/b"]).hasSuffix("/a%2Fb"))
    XCTAssertThrowsError(try endpoint.itemPath(["name": ".."]))
    XCTAssertEqual(
      Endpoint(.workerRoutes, api: api, zoneID: "zone").path, "/zones/zone/workers/routes")
    XCTAssertNil(Resource.registrar.create)
    XCTAssertFalse(Resource.registrar.canDelete)
  }
  var r2: R2Client {
    R2Client(
      credentials: ObjectCredentials(
        accountID: accountID, accessKey: "AKIDEXAMPLE", secretKey: "fixture-secret",
        publicOrigin: "", allowWrites: true), bucket: "photos")
  }
  func testR2SignatureCanonicalEscapingAndDeterminism() throws {
    let date = Date(timeIntervalSince1970: 0)
    let first = try r2.request(
      "GET", key: "旅行/a+b c.png", query: ["prefix": "folder+", "list-type": "2"], date: date)
    let second = try r2.request(
      "GET", key: "旅行/a+b c.png", query: ["list-type": "2", "prefix": "folder+"], date: date)
    XCTAssertEqual(
      first.value(forHTTPHeaderField: "Authorization"),
      second.value(forHTTPHeaderField: "Authorization"))
    // Independent Python hashlib/hmac SigV4 fixture.
    XCTAssertEqual(
      first.value(forHTTPHeaderField: "Authorization"),
      "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/19700101/auto/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=a76ff7111453f8413da348a6739a42151a6cd38813afdde5696e00e92436e85c"
    )
    XCTAssertEqual(first.value(forHTTPHeaderField: "x-amz-date"), "19700101T000000Z")
    XCTAssertTrue(first.url!.absoluteString.contains("a%2Bb%20c.png"))
    XCTAssertTrue(first.url!.absoluteString.contains("prefix=folder%2B"))
    XCTAssertTrue(
      first.value(forHTTPHeaderField: "Authorization")!.contains("/19700101/auto/s3/aws4_request"))
    XCTAssertEqual(
      R2Client.hash(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    let changed = try r2.request("GET", key: "different", date: date)
    XCTAssertNotEqual(
      first.value(forHTTPHeaderField: "Authorization"),
      changed.value(forHTTPHeaderField: "Authorization"))
  }
  func testR2RejectsTraversalAndInvalidBucket() {
    for key in ["", "../secret", "a/../b", "a/./b", "line\nname"] {
      XCTAssertThrowsError(try r2.request("PUT", key: key))
    }
    let invalid = R2Client(credentials: r2.credentials, bucket: "BAD BUCKET")
    XCTAssertThrowsError(try invalid.request("GET"))
  }
  func testR2XMLDecodingAndMalformedInput() throws {
    let xml = Data(
      "<ListBucketResult><Contents><Key>folder/a&amp;b.png</Key><Size>123</Size><ETag>&quot;abc&quot;</ETag></Contents><Contents><Key>other</Key><Size>4</Size></Contents><CommonPrefixes><Prefix>folder/</Prefix></CommonPrefixes><NextContinuationToken>next+token</NextContinuationToken></ListBucketResult>"
        .utf8)
    let parsed = try R2XML.decode(xml)
    XCTAssertEqual(parsed.records.count, 2)
    XCTAssertEqual(parsed.records[0]["Key"], "folder/a&b.png")
    XCTAssertEqual(parsed.records[1]["Size"], "4")
    XCTAssertEqual(parsed.values["Prefix"], ["folder/"])
    XCTAssertEqual(parsed.values["NextContinuationToken"], ["next+token"])
    XCTAssertThrowsError(try R2XML.decode(Data("<broken".utf8)))
    XCTAssertEqual(R2Client.xmlEscape("a&<>\"'"), "a&amp;&lt;&gt;&quot;&apos;")
  }
  func testDNSOwnerAndStructuredPayload() throws {
    XCTAssertEqual(try DNSRules.owner("@", zone: "example.com"), "example.com")
    XCTAssertEqual(try DNSRules.owner("BLOG", zone: "example.com"), "blog.example.com")
    XCTAssertEqual(try DNSRules.owner("*.example.com.", zone: "example.com"), "*.example.com")
    for bad in ["other.net", "bad..example.com", "-bad", ""] {
      XCTAssertThrowsError(try DNSRules.owner(bad, zone: "example.com"))
    }
    let raw = try DNSRules.payload(
      type: "MX", name: "@", content: "mail.example.com", ttl: 300, proxied: false, priority: 10,
      comment: "Mail", tags: "owner:infra", structured: "{}", zone: "example.com")
    let value = try JSON(data: raw)
    XCTAssertEqual(value["priority"].string, "10")
    XCTAssertEqual(value["tags"].items.first?.string, "owner:infra")
    XCTAssertEqual(value["name"].string, "example.com")
    XCTAssertThrowsError(
      try DNSRules.payload(
        type: "A", name: "@", content: "192.0.2.1", ttl: 2, proxied: false, priority: 10,
        comment: "", tags: "", structured: "{}", zone: "example.com"))
  }
}
