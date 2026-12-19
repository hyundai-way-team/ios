import XCTest
@testable import Way
import WayDomain
import WayTmapMap

@MainActor
final class PreparePickupViewTests: XCTestCase {
  private let pin = LatLng(37.5567, 126.942)
  private let car = LatLng(37.557213, 126.958694)

  private func checked(_ path: [LatLng]) -> PreparePickupView.CheckResult {
    .checked(PickupPointCheck(
      point: PickupPoint(location: pin, description: LocationDescription(title: "신촌역 앞", detail: "서울 마포구 신촌로 90"), distanceFromPlaceMeters: nil),
      route: RoutePreview(distanceMeters: 2_536, durationSeconds: 787, path: path),
      arrivalAtMillis: 0,
      restriction: .notFound
    ))
  }

  func testRouteLine_isDrawnOnlyForATmapRoadWithMoreThanTwoPoints() {
    let road = [car, LatLng(37.5572, 126.95), LatLng(37.5567, 126.95), pin]
    XCTAssertEqual(road, PreparePickupView.routeLine(checked(road), fromTmap: true))
    XCTAssertNil(PreparePickupView.routeLine(checked(road), fromTmap: false), "데모 모드의 모의 주행 길과 키 없는 앱은 전처럼 선을 긋지 않아요")
    XCTAssertNil(PreparePickupView.routeLine(checked([car, pin]), fromTmap: true), "서버 답과 직선 어림은 두 점이라 선을 긋지 않아요")
    XCTAssertNil(PreparePickupView.routeLine(checked([]), fromTmap: true))
    XCTAssertNil(PreparePickupView.routeLine(.idle, fromTmap: true))
    XCTAssertNil(PreparePickupView.routeLine(.checking, fromTmap: true))
    XCTAssertNil(PreparePickupView.routeLine(.failed("현재 위치를 알 수 없어요"), fromTmap: true))
  }

  func testCheckedPoint_isTheDescribedPickupPoint() {
    XCTAssertEqual(LocationDescription(title: "신촌역 앞", detail: "서울 마포구 신촌로 90"), PreparePickupView.checkedPoint(checked([car, pin]))?.description)
    XCTAssertNil(PreparePickupView.checkedPoint(.checking))
    XCTAssertNil(PreparePickupView.checkedPoint(.idle))
  }

  func testDemoMode_drawsNoLineForTheSimulatedRoad() async throws {
    let suite = "PreparePickupViewTests"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    let historyFile = FileManager.default.temporaryDirectory.appendingPathComponent("PreparePickupViewTests-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: historyFile) }
    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile)

    let check = try await model.checkPoint(pin, place: nil)
    XCTAssertGreaterThan(check.route.path.count, 2, "모의 주행은 꺾이는 길을 줘요")
    XCTAssertNil(PreparePickupView.routeLine(.checked(check), fromTmap: model.usesTmapRoutes), "그래도 develop 과 같이 지도에는 선이 없어요")
    XCTAssertNil(model.tmapAttribution(place: nil, point: check.point, routeLine: nil))
  }

  private func model(demoMode: Bool, key: String?) throws -> AppModel {
    let suite = "PreparePickupViewTests.engine"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let historyFile = FileManager.default.temporaryDirectory.appendingPathComponent("PreparePickupViewTests-\(UUID().uuidString).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: historyFile) }
    return AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: demoMode, tmapAppKey: key), defaults: defaults, historyFile: historyFile)
  }

  func testMapEngine_isTmapOnlyWithTheSdkAKeyAndRealMode() throws {
    XCTAssertEqual(.mapKit, try model(demoMode: false, key: nil).tmapMap.engine, "키가 없으면 Apple 지도예요")
    XCTAssertEqual(.mapKit, try model(demoMode: true, key: "test-key").tmapMap.engine, "데모 모드는 TMAP 을 부르지 않아요")
    let real = try model(demoMode: false, key: "test-key")
    XCTAssertEqual(TmapMapSDK.isLinked ? .tmap : .mapKit, real.tmapMap.engine, "SDK 를 넣은 빌드만 TMAP 지도예요")
  }

  func testMapEngine_staysMapKitAfterATmapFailureUntilTheAppRestarts() throws {
    let session = TmapMapSession(appKey: "test-key", sdkLinked: true, log: { _ in })
    XCTAssertEqual(.tmap, session.engine)
    TmapMapLoad(session: session).authFailed()
    XCTAssertEqual(.mapKit, session.engine)
    let next = TmapMapLoad(session: session)
    next.loaded()
    XCTAssertEqual(.mapKit, session.engine, "같은 앱 실행에서는 다시 TMAP 지도를 띄우지 않아요")

    let real = try model(demoMode: false, key: "test-key")
    real.tmapMap.fail(.loadTimedOut)
    XCTAssertEqual(.mapKit, real.tmapMap.engine)
  }
}
