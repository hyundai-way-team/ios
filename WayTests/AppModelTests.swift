import XCTest
@testable import Way
import WayCarScreens
import WayData
import WayDomain
import WayTmap

@MainActor
final class AppModelTests: XCTestCase {
  private final class Host: CarScreenHost {
    var homes: [CarHomeContent] = []
    var infos: [CarInfoContent] = []

    func showHome(_ content: CarHomeContent) { homes.append(content) }
    func pushInfo(_ content: CarInfoContent) { infos.append(content) }
    func updateInfo(_ content: CarInfoContent) { infos.append(content) }
    func showPickup(_ content: CarInfoContent) { infos.append(content) }
    func popToHome() {}
    func presentAlert(_ content: CarAlertContent) {}
    func dismissAlert() {}
    func open(_ url: URL) {}
  }

  private final class StepClock: WayClock, @unchecked Sendable {
    var millis: Int64

    init(_ millis: Int64) {
      self.millis = millis
    }

    func now() -> Int64 { millis }

    @MainActor
    func sleep(milliseconds: Int64) async throws {}
  }

  private let suite = "AppModelTests"
  private var defaults: UserDefaults!
  private var historyFile: URL!

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
    historyFile = FileManager.default.temporaryDirectory.appendingPathComponent("AppModelTests-\(UUID().uuidString).json")
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: historyFile)
  }

  func testRealMode_searchesPlacesWithTmapOnlyWhenThereIsAKey() {
    let noKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(noKey.places is MapKitPlaceRepository)
    XCTAssertFalse(noKey.asksTmapForPlaces)

    let blank = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false, tmapAppKey: " "), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(blank.places is MapKitPlaceRepository)

    let withKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(withKey.places is TmapPlaceRepository)
    XCTAssertTrue(withKey.asksTmapForPlaces)

    let demo = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(demo.places is ApiPlaceRepository, "데모 모드는 키가 있어도 앱 안 가짜 서버를 써요")
    XCTAssertFalse(demo.asksTmapForPlaces)
  }

  func testRealMode_asksTmapForRoutesOnlyWhenThereIsAKey() {
    let noKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(noKey.routeEstimator is ServerRouteEstimator, "키가 없으면 전처럼 서버, 그다음 직선 어림이에요")
    XCTAssertFalse(noKey.usesTmapRoutes)

    let blank = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false, tmapAppKey: " "), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(blank.routeEstimator is ServerRouteEstimator)

    let withKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(withKey.routeEstimator is TmapRouteEstimator)
    XCTAssertEqual(60_000, withKey.routeEstimator?.refreshMillis, "TMAP 이 답하기 전에는 서버처럼 60초마다 물어요")
    XCTAssertTrue(withKey.usesTmapRoutes)

    let demo = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertNil(demo.routeEstimator, "데모 모드는 모의 주행의 길을 써요")
    XCTAssertFalse(demo.usesTmapRoutes)
  }

  func testPickupMapAttribution_namesOnlyTheTmapDataOnScreen() {
    let line = [LatLng(37.5572, 126.9587), LatLng(37.5570, 126.9500), LatLng(37.5567, 126.942)]
    let tmapPlace = Place(id: "tmap:187420", name: "현대백화점 신촌점", address: "서울특별시 서대문구 신촌로 83", location: LatLng(37.556, 126.9359))
    let applePlace = Place(id: "mk:37.556,126.9359", name: "현대백화점 신촌점", address: "서울특별시 서대문구 신촌로 83", location: LatLng(37.556, 126.9359))
    let applePoint = PickupPoint(location: LatLng(37.5567, 126.942), description: LocationDescription(title: "신촌로 앞", detail: "신촌로 · 노고산동 · 서울특별시"), distanceFromPlaceMeters: nil)

    let noKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false), defaults: defaults, historyFile: historyFile)
    XCTAssertNil(noKey.tmapAttribution(place: nil, point: nil, routeLine: nil))
    XCTAssertNil(noKey.tmapAttribution(place: applePlace, point: applePoint, routeLine: line))

    let withKey = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertNil(withKey.tmapAttribution(place: nil, point: nil, routeLine: nil), "키만 있고 화면에 TMAP 자료가 없으면 적지 않아요")
    XCTAssertNil(withKey.tmapAttribution(place: applePlace, point: applePoint, routeLine: nil), "TMAP 이 답하지 못해 Apple 지도와 서버 답을 쓰면 적지 않아요")
    XCTAssertEqual("장소 TMAP", withKey.tmapAttribution(place: tmapPlace, point: applePoint, routeLine: nil))
    XCTAssertEqual("경로 TMAP", withKey.tmapAttribution(place: applePlace, point: applePoint, routeLine: line))
    XCTAssertEqual("경로·장소 TMAP", withKey.tmapAttribution(place: tmapPlace, point: applePoint, routeLine: line))

    let demo = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true, tmapAppKey: "test-key"), defaults: defaults, historyFile: historyFile)
    XCTAssertNil(demo.tmapAttribution(place: nil, point: applePoint, routeLine: line), "모의 주행의 선은 TMAP 이 아니에요")
  }

  func testDemoMode_carHomeShowsPreparedHistoryAndDemo_andDemoPickupCanStart() async throws {
    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile)
    model.prepared.save(AppModel.demoCandidate)
    let host = Host()
    await model.carSession.attach(host)
    defer { model.carSession.detach() }

    let home = try XCTUnwrap(host.homes.last)
    XCTAssertEqual(["준비한 픽업", "최근 픽업", "데모"], home.sections.map(\.title))

    await model.carSession.select("demo")
    let confirm = try XCTUnwrap(host.infos.last)
    XCTAssertEqual(["출발"], confirm.buttons.map(\.title), "\(confirm)")
  }

  func testCarHome_stopsShowingAPreparedTmapPlace_aDayAfterItWasSaved() async throws {
    let clock = StepClock(1_800_000_000_000)
    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile, clock: clock)
    let station = Place(id: "tmap:1102539", name: "신촌역[2호선]", address: "서울 마포구 노고산동", location: LatLng(37.5552756, 126.9367251))
    model.prepared.save(PickupCandidate(passenger: FakeWorld.contacts[0], place: station, pickupPoint: LatLng(37.5554, 126.937)))
    let host = Host()
    await model.carSession.attach(host)
    defer { model.carSession.detach() }
    XCTAssertEqual("신촌역[2호선]", host.homes.last?.sections.first?.items.first?.detail)

    clock.millis += TmapRetention.keepMillis
    await model.carSession.reloadHome()
    let prepared = try XCTUnwrap(host.homes.last?.sections.first)
    XCTAssertEqual("준비한 픽업", prepared.title)
    XCTAssertEqual("휴대폰에서 고른 위치", prepared.items.first?.detail)
  }

  func testPhoneCanCancelThePickup_whenCarPlayIsGone() async throws {
    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile)
    let host = Host()
    await model.carSession.attach(host)
    await model.carSession.select("demo")
    await model.carSession.perform(.start)
    XCTAssertEqual(.driving, model.coordinator.state?.phase)
    model.carSession.detach()

    model.cancelPickup()
    XCTAssertNil(model.coordinator.state)
    XCTAssertFalse(model.coordinator.hasActivePickup)
  }

  func testOutsideDemo_vehicleIsRequired() {
    let demo = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile)
    XCTAssertFalse(demo.needsVehicle, "데모 모드는 데모 차량을 써요")

    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: false), defaults: defaults, historyFile: historyFile)
    XCTAssertTrue(model.needsVehicle)
    model.vehicleStore.save(MyVehicle(description: "검은색 쏘나타", plateNumber: "34나 5678", driverName: "박운전"))
    XCTAssertFalse(model.needsVehicle)
  }
}
