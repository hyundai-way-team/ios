import Foundation
import WayPassenger
import XCTest

@MainActor
final class PassengerLinkTests: XCTestCase {
  private let token = "EqLaTAHxQBNG4s0peA4slA"

  func testParse_readsServerAndToken() throws {
    let link = try XCTUnwrap(PassengerLink.parse(URL(string: "https://way.posktop.duckdns.org/p/\(token)")!))
    XCTAssertEqual(token, link.token)
    XCTAssertEqual("https://way.posktop.duckdns.org", link.server.absoluteString)
    XCTAssertEqual("https://way.posktop.duckdns.org/p/\(token)", link.pageURL.absoluteString)
  }

  func testParse_keepsLocalServerPortForSimulator() throws {
    let link = try XCTUnwrap(PassengerLink.parse(URL(string: "http://localhost:8080/p/\(token)/?utm=sms#x")!))
    XCTAssertEqual("http://localhost:8080", link.server.absoluteString)
    XCTAssertEqual(token, link.token)
  }

  func testParse_rejectsAnythingElse() {
    let bad = [
      "https://way.test/p/\(token.dropLast())",
      "https://way.test/p/\(token)A",
      "https://way.test/p/EqLaTAHxQBNG4s0peA4sl+",
      "https://way.test/p/EqLaTAHxQBNG4s0peA4sl%2F",
      "https://way.test/q/\(token)",
      "https://way.test/p/\(token)/open",
      "https://way.test/api/p/\(token)",
      "ftp://way.test/p/\(token)",
      "https://user:pw@way.test/p/\(token)",
      "way://p/\(token)",
    ]
    for text in bad {
      XCTAssertNil(PassengerLink.parse(URL(string: text)!), text)
    }
  }

  func testStore_remembersLastLinkForTwelveHours() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "PassengerLinkTests"))
    defaults.removePersistentDomain(forName: "PassengerLinkTests")
    var now: Int64 = 1_000
    let store = PassengerLinkStore(defaults: defaults, now: { now })
    XCTAssertNil(store.load())

    let link = try XCTUnwrap(PassengerLink.parse(URL(string: "https://way.test/p/\(token)")!))
    store.save(link)
    now += PassengerLinkStore.retentionMillis - 1
    XCTAssertEqual(link, store.load())

    now += 1
    XCTAssertNil(store.load())
    XCTAssertNil(defaults.string(forKey: "way.passenger.lastLink"))
  }
}
