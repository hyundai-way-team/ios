import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport

final class TmapLinksTests: XCTestCase {
  private let alley = LatLng(37.5567, 126.942)
  private let place = "신촌 XX 빌라 골목 입구 앞"
  private let encodedName = "%EC%8B%A0%EC%B4%8C%20XX%20%EB%B9%8C%EB%9D%BC%20%EA%B3%A8%EB%AA%A9%20%EC%9E%85%EA%B5%AC%20%EC%95%9E"

  func testUnofficialScheme_putsLongitudeFirst_withSixDecimals_andEncodesKorean() {
    XCTAssertEqual("tmap://?rGoName=\(encodedName)&rGoX=126.942000&rGoY=37.556700", TmapLinks.unofficialScheme(name: place, destination: alley).absoluteString)
    XCTAssertEqual("tmapku://?rGoName=\(encodedName)&rGoX=126.942000&rGoY=37.556700", TmapLinks.unofficialScheme(name: place, destination: alley, scheme: "tmapku").absoluteString)
  }

  func testAppRoute_isTheOfficialHttpsLinkWithTheKey() {
    XCTAssertEqual(
      "https://apis.openapi.sk.com/tmap/app/routes?appKey=test-key&goalname=\(encodedName)&goalx=126.942000&goaly=37.556700",
      TmapLinks.appRoute(appKey: "test-key", name: place, destination: alley).absoluteString
    )
  }

  func testPhoneRoute_usesTheOfficialLinkOnlyWithAKey() {
    let scheme = TmapLinks.unofficialScheme(name: place, destination: alley)
    XCTAssertEqual(scheme, TmapLinks.phoneRoute(appKey: nil, name: place, destination: alley))
    XCTAssertEqual(scheme, TmapLinks.phoneRoute(appKey: "  ", name: place, destination: alley))
    XCTAssertEqual(TmapLinks.appRoute(appKey: "test-key", name: place, destination: alley), TmapLinks.phoneRoute(appKey: " test-key ", name: place, destination: alley))
  }

  func testReservedCharacters_areEncoded_soANameCannotAddParameters() {
    XCTAssertEqual("%EC%97%B0%EB%82%A8%EB%8F%99%2000%20%EC%8B%9D%EB%8B%B9%20%26%20%EC%B9%B4%ED%8E%98%3D1", TmapLinks.encode("연남동 00 식당 & 카페=1"))
    XCTAssertEqual("a-b.c_d~e%2Bf%2A", TmapLinks.encode("a-b.c_d~e+f*"))
  }

  func testCoordinates_round() {
    XCTAssertEqual("126.942000", TmapLinks.coordinate(126.942))
    XCTAssertEqual("-33.123457", TmapLinks.coordinate(-33.1234567))
    XCTAssertEqual("126.000000", TmapLinks.coordinate(126.0000005))
    XCTAssertEqual("0.007812", TmapLinks.coordinate(0.0078125))
  }

  func testAppStore() {
    XCTAssertEqual("https://apps.apple.com/kr/app/id431589174", TmapLinks.appStore.absoluteString)
    XCTAssertEqual(["tmap", "tmapku"], TmapLinks.schemes)
  }

  func testCar_opensTmapSchemeOnlyWhenChosenAndInstalled() {
    let maps = MapsLinks.directions(to: alley)
    XCTAssertEqual(maps, DirectionsLinks.car(to: alley, name: place, app: .appleMaps, tmapScheme: "tmap"))
    XCTAssertEqual(maps, DirectionsLinks.car(to: alley, name: place, app: .tmap, tmapScheme: nil))
    XCTAssertEqual(TmapLinks.unofficialScheme(name: place, destination: alley, scheme: "tmapku"), DirectionsLinks.car(to: alley, name: place, app: .tmap, tmapScheme: "tmapku"))
  }

  func testPhone_usesTheOfficialLinkWithAKey_andMapsOtherwise() {
    XCTAssertEqual(MapsLinks.directions(to: alley), DirectionsLinks.phone(to: alley, name: place, app: .tmap, tmapScheme: nil, appKey: "test-key"))
    XCTAssertEqual(TmapLinks.appRoute(appKey: "test-key", name: place, destination: alley), DirectionsLinks.phone(to: alley, name: place, app: .tmap, tmapScheme: "tmap", appKey: "test-key"))
    XCTAssertEqual(TmapLinks.unofficialScheme(name: place, destination: alley), DirectionsLinks.phone(to: alley, name: place, app: .tmap, tmapScheme: "tmap", appKey: nil))
  }

  func testInstalledScheme_isTheFirstThatOpens() {
    XCTAssertEqual("tmap", DirectionsLinks.installedTmapScheme { _ in true })
    XCTAssertEqual("tmapku", DirectionsLinks.installedTmapScheme { $0.scheme == "tmapku" })
    XCTAssertNil(DirectionsLinks.installedTmapScheme { _ in false })
  }
}

@MainActor
final class FakeCarRouteAPI: CarRouteAPI {
  var answer: ApiState<CarRouteResponse>
  var asked: [(LatLng, LatLng)] = []

  init(_ answer: ApiState<CarRouteResponse>) {
    self.answer = answer
  }

  func carRoute(from: LatLng, to: LatLng) async -> ApiState<CarRouteResponse> {
    asked.append((from, to))
    return answer
  }
}

@MainActor
final class HangingCarRouteAPI: CarRouteAPI {
  let clock: ManualClock
  var cancelled = false

  init(clock: ManualClock) {
    self.clock = clock
  }

  func carRoute(from: LatLng, to: LatLng) async -> ApiState<CarRouteResponse> {
    do {
      try await clock.sleep(milliseconds: 600_000)
    } catch {
      cancelled = true
    }
    return .fail(FailState(code: ApiErrors.networkCode, message: ApiErrors.networkMessage))
  }
}

@MainActor
final class ServerRouteEstimatorTests: XCTestCase {
  private let car = LatLng(37.557213, 126.958694)
  private let pickup = LatLng(37.5567, 126.942)

  func testServerAnswer_becomesTheRoutePreview() async throws {
    let estimator = ServerRouteEstimator(api: FakeCarRouteAPI(.success(CarRouteResponse(meters: 2_100, seconds: 330, source: "tmap"))))
    let route = try await estimator.estimate(from: car, to: pickup)
    XCTAssertEqual(RoutePreview(distanceMeters: 2_100, durationSeconds: 330, path: [car, pickup]), route)
    XCTAssertEqual(60_000, estimator.refreshMillis)
    XCTAssertEqual(15_000, StraightLineRouteEstimator().refreshMillis)
  }

  func testAnyFailure_fallsBackToTheStraightLine() async throws {
    let guess = try await StraightLineRouteEstimator().estimate(from: car, to: pickup)
    let offline = ServerRouteEstimator(api: FakeCarRouteAPI(.fail(FailState(code: ApiErrors.networkCode, message: ApiErrors.networkMessage))))
    let broken = ServerRouteEstimator(api: FakeCarRouteAPI(.success(CarRouteResponse(meters: -1, seconds: 10, source: "tmap"))))
    let offlineRoute = try await offline.estimate(from: car, to: pickup)
    let brokenRoute = try await broken.estimate(from: car, to: pickup)
    XCTAssertEqual(guess, offlineRoute)
    XCTAssertEqual(guess, brokenRoute)
  }

  func testOverHttp_callsRoutesCar_withLatLngQueries_andAShortTimeout() async throws {
    StubURLProtocol.reset([.http(status: 200, body: #"{"meters":2100,"seconds":330,"source":"osrm"}"#), .http(status: 503, body: "")])
    let api = WayApiClient(serverURL: URL(string: "https://way.test")!, session: StubURLProtocol.session())

    let answer = await api.carRoute(from: car, to: pickup)
    XCTAssertEqual(.success(CarRouteResponse(meters: 2_100, seconds: 330, source: "osrm")), answer)
    let sent = try XCTUnwrap(StubURLProtocol.requests.first?.request)
    XCTAssertEqual("GET", sent.httpMethod)
    XCTAssertEqual("https://way.test/api/routes/car?fromLat=37.557213&fromLng=126.958694&toLat=37.5567&toLng=126.942", sent.url?.absoluteString)
    XCTAssertEqual(8, sent.timeoutInterval)

    let fallback = try await ServerRouteEstimator(api: api).estimate(from: car, to: pickup)
    let guess = try await StraightLineRouteEstimator().estimate(from: car, to: pickup)
    XCTAssertEqual(guess, fallback)
  }

  func testASlowServer_isGivenUpAfterEightSecondsInAll() async throws {
    let clock = ManualClock()
    let api = HangingCarRouteAPI(clock: clock)
    let estimator = ServerRouteEstimator(api: api, clock: clock)
    let task = Task { try await estimator.estimate(from: car, to: pickup) }

    await clock.advance(by: 7_999)
    XCTAssertFalse(api.cancelled)
    XCTAssertEqual(2, clock.pendingSleeps)

    await clock.advance(by: 2)
    let route = try await task.value
    let guess = try await StraightLineRouteEstimator().estimate(from: car, to: pickup)
    XCTAssertEqual(guess, route)
    XCTAssertTrue(api.cancelled, "늦은 서버 물음은 끊어요")
    XCTAssertEqual(0, clock.pendingSleeps)
  }

  func testPhoneNavigator_asksTheServerOncePerMinute_andScalesInBetween() async throws {
    let clock = ManualClock()
    let source = FakeLocationSource(LatLng(37.51, 127.0))
    let api = FakeCarRouteAPI(.success(CarRouteResponse(meters: 2_000, seconds: 300, source: "tmap")))
    let nav = PhoneNavigator(location: source, handoff: RecordingHandoff(), estimator: ServerRouteEstimator(api: api), clock: clock)
    var meters: [Int] = []
    let subscription = nav.events.subscribe { if case .progress(_, _, let m, _) = $0 { meters.append(m) } }
    defer {
      nav.stopGuidance()
      subscription.cancel()
    }

    try await nav.startGuidance(destination: LatLng(37.5, 127.0), name: "골목 앞", address: "")
    await clock.runCurrent()
    XCTAssertEqual(1, api.asked.count)
    XCTAssertEqual(2_000, meters.last)

    source.here = LatLng(37.505, 127.0)
    await clock.advance(by: 57_001)
    XCTAssertEqual(1, api.asked.count)
    XCTAssertEqual(1_000, meters.last ?? 0, accuracy: 5, "반쯤 왔으니 마지막 답의 절반쯤으로 줄여 써요")

    await clock.advance(by: 3_000)
    XCTAssertEqual(2, api.asked.count)
  }
}
