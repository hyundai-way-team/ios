import Foundation
import WayData
import WayPassenger
import WayTestSupport
import XCTest

@MainActor
final class PassengerSessionTests: XCTestCase {
  private let clock = ManualClock(startMillis: 1_794_184_000_000)
  private let viewPath = "/api/p/\(Frames.token)"

  private func session(load: PassengerStubProtocol.Reply, sockets: ScriptedSockets, alerts: RecordedAlerts) -> PassengerSession {
    PassengerStubProtocol.reset(["GET \(viewPath)": load, "POST \(viewPath)/open": .http(status: 204, body: "")])
    let client = PassengerClient(link: Frames.link, session: PassengerStubProtocol.session(), transport: sockets, clock: clock)
    return PassengerSession(client: client, clock: clock, alerts: alerts)
  }

  private func waitUntil(_ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<200 where !condition() {
      try? await Task.sleep(nanoseconds: 5_000_000)
      await drainMainActor()
    }
    XCTAssertTrue(condition(), file: file, line: line)
  }

  private func opens() -> Int {
    PassengerStubProtocol.requests.filter { $0.request.url?.path == "\(viewPath)/open" }.count
  }

  func testTransitionsWhileWatching_alertOnceEach() async throws {
    let alerts = RecordedAlerts()
    let sockets = ScriptedSockets([[
      try Frames.event(.enRoute),
      try Frames.event(.arrivingSoon),
      try Frames.event(.arrivingSoon),
      try Frames.event(.arrived, waitSeconds: 90),
      try Frames.event(.arrived, waitSeconds: 90),
    ]])
    let session = session(load: .http(status: 200, body: try Frames.text(.enRoute)), sockets: sockets, alerts: alerts)
    session.start()
    await waitUntil { session.view?.phase == .arrived && self.opens() == 1 }

    XCTAssertEqual([PassengerTexts.arrivingSoonAlert(), PassengerTexts.arrivedAlert(waitSeconds: 90)], alerts.alerts)
    XCTAssertTrue(session.isRunning)

    sockets.connections[0].push(try Frames.event(.boarded))
    await waitUntil { session.view?.phase == .boarded }
    XCTAssertFalse(session.isRunning)
    XCTAssertEqual(2, alerts.alerts.count)
    XCTAssertEqual(1, opens())
  }

  func testFirstLoad_isNotAnAlert() async throws {
    let alerts = RecordedAlerts()
    let sockets = ScriptedSockets([[try Frames.event(.arrived)]])
    let session = session(load: .http(status: 200, body: try Frames.text(.arrived)), sockets: sockets, alerts: alerts)
    session.start()
    await waitUntil { sockets.urls.count == 1 && self.opens() == 1 }
    await drainMainActor()
    XCTAssertEqual(.arrived, session.view?.phase)
    XCTAssertEqual([], alerts.alerts)
  }

  func testStopAndStart_reloadsWithoutRepeatingOpenOrAlerts() async throws {
    let alerts = RecordedAlerts()
    let sockets = ScriptedSockets([[try Frames.event(.enRoute)], [try Frames.event(.arrivingSoon)]])
    let session = session(load: .http(status: 200, body: try Frames.text(.enRoute)), sockets: sockets, alerts: alerts)
    session.start()
    await waitUntil { sockets.urls.count == 1 && self.opens() == 1 }

    session.stop()
    await drainMainActor()
    XCTAssertFalse(session.isRunning)
    XCTAssertTrue(sockets.connections[0].cancelled)

    PassengerStubProtocol.reset(["GET \(viewPath)": .http(status: 200, body: try Frames.text(.arrivingSoon))])
    session.start()
    await waitUntil { sockets.urls.count == 2 && session.view?.phase == .arrivingSoon }
    await drainMainActor()
    XCTAssertEqual([], alerts.alerts)
    XCTAssertEqual(0, opens())
  }

  func testUnknownLink_isGoneWithoutSocket() async throws {
    let sockets = ScriptedSockets()
    let session = session(load: .http(status: 404, body: ""), sockets: sockets, alerts: RecordedAlerts())
    session.start()
    await waitUntil { session.state == .gone }
    XCTAssertEqual(0, sockets.urls.count)
    XCTAssertFalse(session.isRunning)
  }

  func testLinkVanishesWhileWatching_isGone() async throws {
    let sockets = ScriptedSockets([[try Frames.event(.enRoute), .closed(code: 1008)]])
    let session = session(load: .http(status: 200, body: try Frames.text(.enRoute)), sockets: sockets, alerts: RecordedAlerts())
    session.start()
    await waitUntil { session.state == .gone }
    XCTAssertFalse(session.isRunning)
  }

  func testOffline_showsUnreachableThenRetries() async throws {
    let sockets = ScriptedSockets()
    let session = session(load: .failure(.notConnectedToInternet), sockets: sockets, alerts: RecordedAlerts())
    session.start()
    await waitUntil { session.state == .unreachable }
    XCTAssertFalse(session.isRunning)

    PassengerStubProtocol.reset(["GET \(viewPath)": .http(status: 200, body: try Frames.text(.enRoute))])
    session.start()
    await waitUntil { session.view?.phase == .enRoute && sockets.urls.count == 1 }
  }

  func testClockOffset_followsServerNow() async throws {
    let serverNow = clock.now() + 5_000
    let sockets = ScriptedSockets()
    let session = session(load: .http(status: 200, body: try Frames.text(.enRoute, serverNow: serverNow)), sockets: sockets, alerts: RecordedAlerts())
    session.start()
    await waitUntil { session.view != nil }
    XCTAssertEqual(5_000, session.clockOffsetMillis)
    XCTAssertEqual(clock.now(), session.countdown.localMillis(serverMillis: serverNow))
    session.stop()
  }
}
