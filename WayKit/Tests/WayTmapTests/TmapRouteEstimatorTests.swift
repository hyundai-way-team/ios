import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport
import WayTmap

@MainActor
final class TmapRouteEstimatorTests: XCTestCase {
  private let car = LatLng(37.557213, 126.958694)
  private let pickup = LatLng(37.5567, 126.942)
  private let clock = ManualClock(startMillis: seoulMillis("2026-12-20T10:00:00"))

  private func tmap(_ transport: RecordingTransport, callTimeoutMillis: Int64 = TmapClient.callTimeoutMillis) -> TmapClient {
    TmapClient(appKey: "test-key", transport: transport, clock: clock, callTimeoutMillis: callTimeoutMillis, log: { _ in })
  }

  private func estimator(_ client: TmapClient, server: ServerAnswers) -> TmapRouteEstimator {
    TmapRouteEstimator(client: client, fallback: ServerRouteEstimator(api: server, clock: clock), clock: clock)
  }

  private var serverRoute: RoutePreview { RoutePreview(distanceMeters: 2_100, durationSeconds: 330, path: [car, pickup]) }

  func testTmapAnswer_becomesThePreview_withTheRoadLine() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("car-route-full")])
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let route = try await estimator(tmap(transport), server: server).estimate(from: car, to: pickup)

    let tmapRoute = try XCTUnwrap(TmapResponses.route(try TmapFixtures.data("car-route-full")).value)
    XCTAssertEqual(RoutePreview(distanceMeters: 2_536, durationSeconds: 787, path: tmapRoute.path), route)
    XCTAssertEqual(4, route.path.count)
    XCTAssertEqual(0, server.asked, "TMAP 이 답하면 서버에 묻지 않아요")
    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertTrue(sent.bodyText.contains(#""totalValue":"1""#), "선을 그리려고 전체 경로를 받아요: \(sent.bodyText)")
  }

  func testATmapAnswerWithoutALine_keepsTheTwoEnds() throws {
    let totals = try XCTUnwrap(TmapResponses.route(try TmapFixtures.data("car-route-total-only")).value)
    XCTAssertEqual(
      RoutePreview(distanceMeters: totals.meters, durationSeconds: totals.seconds, path: [car, pickup]),
      TmapRouteEstimator.preview(totals, from: car, to: pickup)
    )
  }

  func testWhenTmapCannotAnswer_theServerAnswers() async throws {
    let replies: [RecordingTransport.Reply] = [
      .status(204, Data()),
      try RecordingTransport.fixture("error-400-2902", status: 400),
      .status(500, Data()),
      .failure(.notConnectedToInternet),
      .failure(.timedOut),
      try RecordingTransport.fixture("error-429-quota-exceeded", status: 429),
      try RecordingTransport.fixture("error-429-throttled", status: 429),
      .status(200, Data("{".utf8)),
      RecordingTransport.json(#"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"totalDistance":"1200","totalTime":"Infinity","pointType":"S"}}]}"#),
      RecordingTransport.json(#"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"totalDistance":1e19,"totalTime":300,"pointType":"S"}}]}"#),
    ]
    for reply in replies {
      let transport = RecordingTransport([reply])
      let server = ServerAnswers.route(meters: 2_100, seconds: 330)
      let route = try await estimator(tmap(transport), server: server).estimate(from: car, to: pickup)
      XCTAssertEqual(serverRoute, route, "\(reply)")
      XCTAssertEqual(1, transport.calls, "\(reply)")
      XCTAssertEqual(1, server.asked, "\(reply)")
    }
  }

  func testWhenTheServerFailsToo_theStraightLineAnswers() async throws {
    let transport = RecordingTransport([.status(500, Data())])
    let route = try await estimator(tmap(transport), server: .offline()).estimate(from: car, to: pickup)
    let guess = try await StraightLineRouteEstimator().estimate(from: car, to: pickup)
    XCTAssertEqual(guess, route)
  }

  func testABadKey_turnsTmapOff_andTheServerKeepsAnswering() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-403-invalid-key", status: 403)])
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let routes = estimator(tmap(transport), server: server)

    let first = try await routes.estimate(from: car, to: pickup)
    let second = try await routes.estimate(from: car, to: pickup)
    XCTAssertEqual(serverRoute, first)
    XCTAssertEqual(serverRoute, second)
    XCTAssertEqual(1, transport.calls, "403 뒤에는 TMAP 을 부르지 않아요")
    XCTAssertEqual(2, server.asked)
  }

  func testASlowTmap_isGivenUpAfterThreeAndAHalfSeconds() async throws {
    XCTAssertEqual(3_500, TmapRouteEstimator.timeoutMillis)
    let transport = RecordingTransport([.hang])
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let routes = estimator(tmap(transport, callTimeoutMillis: 60_000), server: server)
    let task = Task { try await routes.estimate(from: car, to: pickup) }
    try await waitUntil("TMAP 물음과 두 시계") { transport.calls == 1 && clock.pendingSleeps == 2 }

    await clock.advance(by: 3_499)
    XCTAssertEqual(0, server.asked)
    await clock.advance(by: 2)
    let route = try await task.value
    XCTAssertEqual(serverRoute, route)
    XCTAssertEqual(1, server.asked)
    try await waitUntil("시계 정리") { clock.pendingSleeps == 0 }
  }

  func testWithBothDefaultTimeouts_aSlowTmapStillGivesWayToTheServer() async throws {
    let transport = RecordingTransport([.hang])
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let routes = estimator(tmap(transport), server: server)
    let task = Task { try await routes.estimate(from: car, to: pickup) }
    try await waitUntil("TMAP 물음과 두 시계") { transport.calls == 1 && clock.pendingSleeps == 2 }

    await clock.advance(by: 3_501)
    let route = try await task.value
    XCTAssertEqual(serverRoute, route)
  }

  func testPhoneNavigator_asksTmapEveryTwoMinutes_andScalesInBetween() async throws {
    XCTAssertEqual(120_000, TmapRouteEstimator.askEveryMillis)
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-full"))
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let routes = estimator(tmap(transport), server: server)
    let location = FakeLocation(LatLng(37.51, 127.0))
    let nav = PhoneNavigator(location: location, handoff: NoHandoff(), estimator: routes, clock: clock)
    var meters: [Int] = []
    let subscription = nav.events.subscribe { if case .progress(_, _, let m, _) = $0 { meters.append(m) } }
    defer {
      nav.stopGuidance()
      subscription.cancel()
    }

    try await nav.startGuidance(destination: LatLng(37.5, 127.0), name: "골목 앞", address: "")
    try await waitUntil("첫 TMAP 답") { meters.last == 2_536 }
    XCTAssertEqual(1, transport.calls)
    XCTAssertEqual(120_000, routes.refreshMillis)

    location.here = LatLng(37.505, 127.0)
    await clock.advance(by: 117_001)
    XCTAssertEqual(1, transport.calls, "서버만 쓸 때는 60초마다 묻지만 TMAP 은 2분마다 물어요")
    XCTAssertEqual(1_268, meters.last ?? 0, accuracy: 5, "그 사이에는 다가간 만큼 줄여 써요")

    await clock.advance(by: 3_000)
    try await waitUntil("두 번째 TMAP 물음") { transport.calls == 2 }
    XCTAssertEqual(0, server.asked)
  }

  func testWrap_keepsTheServerEstimator_whenThereIsNoKey() {
    let server = ServerRouteEstimator(api: ServerAnswers.offline())
    XCTAssertTrue(TmapRouteEstimator.wrap(server, client: nil) === server)
    XCTAssertTrue(TmapRouteEstimator.wrap(server, client: TmapServices.make(appKey: " ")) === server)
    XCTAssertTrue(TmapRouteEstimator.wrap(server, client: TmapServices.make(appKey: "test-key")) is TmapRouteEstimator)
  }

  func testRefreshInterval_followsWhereTheLastAnswerCameFrom() async throws {
    let transport = RecordingTransport([
      try RecordingTransport.fixture("car-route-full"),
      .status(500, Data()),
      try RecordingTransport.fixture("car-route-full"),
    ])
    let routes = estimator(tmap(transport), server: .route(meters: 2_100, seconds: 330))
    XCTAssertEqual(ServerRouteEstimator.askEveryMillis, routes.refreshMillis, "TMAP 이 답하기 전에는 서버처럼 물어요")

    _ = try await routes.estimate(from: car, to: pickup)
    XCTAssertEqual(TmapRouteEstimator.askEveryMillis, routes.refreshMillis)

    _ = try await routes.estimate(from: car, to: LatLng(37.5601, 126.9501))
    XCTAssertEqual(ServerRouteEstimator.askEveryMillis, routes.refreshMillis, "서버가 답했으면 서버처럼 60초마다 물어요")

    _ = try await routes.estimate(from: car, to: LatLng(37.5701, 126.9601))
    XCTAssertEqual(TmapRouteEstimator.askEveryMillis, routes.refreshMillis)
    XCTAssertEqual(3, transport.calls)
  }

  func testWhileTmapCannotAnswer_thePhoneAsksTheServerEveryMinute_asWithoutAKey() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-429-quota-exceeded", status: 429)])
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let nav = PhoneNavigator(location: FakeLocation(car), handoff: NoHandoff(), estimator: estimator(tmap(transport), server: server), clock: clock)
    defer { nav.stopGuidance() }

    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    try await waitUntil("첫 서버 답") { server.asked == 1 }

    await clock.advance(by: ServerRouteEstimator.askEveryMillis + PickupTrack.pollMillis)
    try await waitUntil("1분 뒤 서버 답") { server.asked == 2 }
    await clock.advance(by: ServerRouteEstimator.askEveryMillis)
    try await waitUntil("2분 뒤 서버 답") { server.asked == 3 }
    XCTAssertEqual(1, transport.calls, "오늘 몫이 끝난 TMAP 은 다시 부르지 않아요")
  }

  func testPreview_leavesTenRouteCallsInTheBucket_forTheDrive() async throws {
    XCTAssertEqual(10, TmapRouteEstimator.previewReserve)
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-full"))
    let client = tmap(transport)
    for i in 0..<(TmapGroup.routes.burst - TmapRouteEstimator.previewReserve) {
      _ = await client.carRoute(from: car, to: LatLng(37.50 + Double(i) * 0.001, 127.0))
    }
    XCTAssertEqual(20, transport.calls)
    let server = ServerAnswers.route(meters: 2_100, seconds: 330)
    let routes = estimator(client, server: server)
    let nav = PhoneNavigator(location: FakeLocation(car), handoff: NoHandoff(), estimator: routes, clock: clock)

    let preview = try await nav.preview(destination: pickup, name: "골목 앞")
    XCTAssertEqual(serverRoute, preview, "통에 10번만 남으면 핀을 맞출 때는 서버에 물어요")
    XCTAssertEqual(20, transport.calls)
    XCTAssertEqual(1, server.asked)

    let drive = try await routes.estimate(from: car, to: pickup)
    XCTAssertEqual(2_536, drive.distanceMeters, "가는 길에는 남겨 둔 몫으로 TMAP 에 물어요")
    XCTAssertEqual(21, transport.calls)
  }
}
