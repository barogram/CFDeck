import XCTest

@testable import CFDeckCore

final class DNSStructuredTests: XCTestCase {
  func testAllDocumentedTypesAndStructuredRoundTrip() throws {
    XCTAssertEqual(Set(DNSRules.types).count, 21)
    for type in DNSRules.structuredTypes {
      var template = try JSON(data: Data(DNSRules.dataTemplate(type: type).utf8))
      for key in ["certificate", "public_key", "digest", "fingerprint"]
      where template.fields[key] != nil {
        template[key] = "provided-value"
      }
      if ["URI", "SRV"].contains(type) { template["target"] = "service.example.org" }
      let body = try payload(type, data: template.pretty)
      XCTAssertEqual(body["data"], template, type)
      XCTAssertEqual(body["type"].string, type)
      XCTAssertNotEqual(DNSRules.dataGuide(type: type, english: false), "", type)
      XCTAssertNotEqual(DNSRules.dataGuide(type: type, english: true), "", type)
      if type == "URI" { XCTAssertEqual(body["priority"], .number(10)) }
    }
  }
  func testLocFractionalCoordinatesDecodeAndEncodeWithoutTruncation() throws {
    let bytes = Data(
      #"{"id":"record","type":"LOC","name":"office.example.org","ttl":1,"data":{"altitude":15.75,"lat_seconds":12.345,"long_seconds":23.456}}"#
        .utf8)
    let record = try JSONDecoder().decode(DNSRecord.self, from: bytes)
    let encoded = try JSON(data: JSONEncoder().encode(record))
    XCTAssertEqual(encoded["data"]["altitude"], .number(Decimal(string: "15.75")!))
    let body = try payload("LOC", data: encoded["data"].pretty)
    XCTAssertEqual(body["data"], encoded["data"])
  }
  func testInvalidStructuredValuesHaveActionableErrors() throws {
    for (type, text) in [
      ("CAA", "[]"), ("CAA", "{}"), ("CAA", "not-json"),
      ("CAA", #"{"flags":"0"}"#), ("CAA", #"{"flags":256}"#),
      ("NAPTR", #"{"order":1.5}"#), ("NAPTR", #"{"flags":1}"#),
      ("LOC", #"{"lat_seconds":60}"#), ("LOC", #"{"long_direction":"N"}"#),
      ("LOC", #"{"size":90000001}"#), ("LOC", #"{"lat_degrees":-1}"#),
      ("SRV", #"{"port":65536}"#), ("URI", #"{"weight":true}"#),
      ("DNSKEY", #"{"public_key":""}"#), ("CERT", #"{"certificate":[]}"#),
    ] {
      XCTAssertThrowsError(try payload(type, data: text), type + text)
    }
  }
  func testContentTypesRemainContentAndUriKeepsPriority() throws {
    let a = try payload("A", data: "{}")
    XCTAssertEqual(a["content"], "192.0.2.10")
    XCTAssertNil(a.fields["data"])
    let uri = try payload("URI", data: #"{"target":"https://example.org/","weight":1}"#)
    XCTAssertEqual(uri["priority"], .number(10))
    XCTAssertThrowsError(try payload("UNSUPPORTED", data: "{}"))
  }
  private func payload(_ type: String, data: String) throws -> JSON {
    try JSON(
      data: DNSRules.payload(
        type: type, name: "office", content: "192.0.2.10", ttl: 1,
        proxied: false, priority: 10, comment: "", tags: "", structured: data, zone: "example.org"))
  }
}
