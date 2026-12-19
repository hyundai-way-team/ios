import Foundation
import WayData
import WayPassenger
import WayTestSupport
import XCTest

@MainActor
final class PassengerClientTests: XCTestCase {
  private let clock = ManualClock()
  private let viewPath = "/api/p/\(Frames.token)"

  private func client(_ routes: [String: PassengerStubProtocol.Reply], sockets: ScriptedSockets = ScriptedSockets(), link: PassengerLink = Frames.link) -> PassengerClient {
    PassengerStubProtocol.reset(routes)
    return PassengerClient(link: link, session: PassengerStubProtocol.session(), transport: sockets, clock: clock)
  }

  func testLoad_readsTheServerView() async throws {
    let body = String(decoding: try PassengerViewTests.fixture("passenger-view-en-route"), as: UTF8.self)
    let result = await client(["GET \(viewPath)": .http(status: 200, body: body)]).load()
    XCTAssertEqual(.view(try PassengerViewTests.view("passenger-view-en-route")), result)
    let sent = try XCTUnwrap(PassengerStubProtocol.requests.first)
    XCTAssertEqual("https://way.test/api/p/\(Frames.token)", sent.request.url?.absoluteString)
    XCTAssertEqual("application/json", sent.request.value(forHTTPHeaderField: "Accept"))
  }

  func testLoad_unknownLinkIsGone_otherFailuresAreUnreachable() async {
    let gone = await client([:]).load()
    XCTAssertEqual(.gone, gone)
    let server = await client(["GET \(viewPath)": .http(status: 500, body: "")]).load()
    XCTAssertEqual(.unreachable, server)
    let broken = await client(["GET \(viewPath)": .http(status: 200, body: "{")]).load()
    XCTAssertEqual(.unreachable, broken)
    let offline = await client(["GET \(viewPath)": .failure(.notConnectedToInternet)]).load()
    XCTAssertEqual(.unreachable, offline)
  }

  func testMarkOpened_postsEmptyJson() async throws {
    let opened = await client(["POST \(viewPath)/open": .http(status: 204, body: "")]).markOpened()
    XCTAssertTrue(opened)
    let sent = try XCTUnwrap(PassengerStubProtocol.requests.first)
    XCTAssertEqual("POST", sent.request.httpMethod)
    XCTAssertEqual("https://way.test/api/p/\(Frames.token)/open", sent.request.url?.absoluteString)
    XCTAssertEqual("application/json", sent.request.value(forHTTPHeaderField: "Content-Type"))
    XCTAssertEqual("{}", sent.body.map { String(decoding: $0, as: UTF8.self) })

    let expired = await client(["POST \(viewPath)/open": .http(status: 410, body: "")]).markOpened()
    XCTAssertFalse(expired)
  }

  func testRegisterPush_postsTheDeviceTokenAndEnvironment() async throws {
    let token = PushToken(deviceToken: Data([0x0a, 0xff, 0x00, 0x7b]), environment: .development)
    let registered = await client(["POST \(viewPath)/apns": .http(status: 204, body: "")]).registerPush(token)
    XCTAssertEqual(.registered, registered)
    let sent = try XCTUnwrap(PassengerStubProtocol.requests.first)
    XCTAssertEqual("POST", sent.request.httpMethod)
    XCTAssertEqual("https://way.test/api/p/\(Frames.token)/apns", sent.request.url?.absoluteString)
    XCTAssertEqual("application/json", sent.request.value(forHTTPHeaderField: "Content-Type"))
    XCTAssertEqual(#"{"deviceToken":"0aff007b","environment":"development"}"#, sent.body.map { String(decoding: $0, as: UTF8.self) })

    for status in [400, 404, 410] {
      let refused = await client(["POST \(viewPath)/apns": .http(status: status, body: "")]).registerPush(token)
      XCTAssertEqual(.refused, refused, "\(status)")
    }
    let busy = await client(["POST \(viewPath)/apns": .http(status: 503, body: "")]).registerPush(token)
    XCTAssertEqual(.failed, busy)
    let offline = await client(["POST \(viewPath)/apns": .failure(.notConnectedToInternet)]).registerPush(token)
    XCTAssertEqual(.failed, offline)
  }

  func testLive_endsOnBoardingWithoutReconnecting() async throws {
    let sockets = ScriptedSockets([[try Frames.event(.enRoute), .text("깨진 글"), try Frames.event(.arrived), try Frames.event(.boarded)]])
    var phases: [PassengerView.Phase] = []
    let subscription = client([:], sockets: sockets).live().observe { event in
      if case .view(let view) = event { phases.append(view.phase) }
    }
    defer { subscription.cancel() }
    await clock.advance(by: 10_000)
    XCTAssertEqual([.enRoute, .arrived, .boarded], phases)
    XCTAssertEqual(["wss://way.test/api/p/\(Frames.token)/live"], sockets.urls.map(\.absoluteString))
    XCTAssertTrue(sockets.connections[0].cancelled)
  }

  func testLive_reconnectsAfterTwoSeconds_andStopsWhenTheLinkIsGone() async throws {
    let sockets = ScriptedSockets([
      [try Frames.event(.enRoute), .closed(code: 1011)],
      [try Frames.event(.arrivingSoon), .closed(code: 1008)],
    ])
    let local = PassengerLink.parse(URL(string: "http://localhost:8080/p/\(Frames.token)")!)!
    var events: [String] = []
    let subscription = client([:], sockets: sockets, link: local).live().observe { event in
      switch event {
      case .view(let view): events.append(view.phase.rawValue)
      case .gone: events.append("gone")
      }
    }
    defer { subscription.cancel() }
    await clock.runCurrent()
    XCTAssertEqual(["EN_ROUTE"], events)
    XCTAssertEqual(1, sockets.urls.count)

    await clock.advance(by: 1_999)
    XCTAssertEqual(1, sockets.urls.count)
    await clock.advance(by: 2)
    XCTAssertEqual(["EN_ROUTE", "ARRIVING_SOON", "gone"], events)
    XCTAssertEqual(2, sockets.urls.count)
    XCTAssertEqual("ws://localhost:8080/api/p/\(Frames.token)/live", sockets.urls.last?.absoluteString)

    await clock.advance(by: 60_000)
    XCTAssertEqual(2, sockets.urls.count)
  }

  func testLive_cancelClosesTheSocket() async throws {
    let sockets = ScriptedSockets([[try Frames.event(.enRoute)]])
    let subscription = client([:], sockets: sockets).live().observe { _ in }
    await clock.runCurrent()
    subscription.cancel()
    await drainMainActor()
    XCTAssertTrue(sockets.connections[0].cancelled)
    await clock.advance(by: 10_000)
    XCTAssertEqual(1, sockets.urls.count)
  }
}
