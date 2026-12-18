import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport

@MainActor
final class FakeLocationSource: LocationSource {
  var here: LatLng?
  var tracking = false
  var starts = 0

  init(_ here: LatLng?) {
    self.here = here
  }

  func currentLocation() async -> LatLng? { here }

  func startTracking() {
    tracking = true
    starts += 1
  }

  func stopTracking() {
    tracking = false
  }
}

@MainActor
final class RecordingHandoff: NavigationHandoff {
  var navigatedTo: [LatLng] = []
  var defaultOpened = 0

  func navigate(to destination: LatLng, name: String) throws {
    navigatedTo.append(destination)
  }

  func openDefaultNavigation() throws {
    defaultOpened += 1
  }
}

@MainActor
final class SlowEstimator: RouteEstimator {
  private let clock: ManualClock
  private let waits: [Int64]
  private(set) var calls = 0

  init(clock: ManualClock, waits: [Int64]) {
    self.clock = clock
    self.waits = waits
  }

  func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    let wait = calls < waits.count ? waits[calls] : 0
    calls += 1
    if wait > 0 { try await clock.sleep(milliseconds: wait) }
    return try await StraightLineRouteEstimator().estimate(from: from, to: to)
  }
}

@MainActor
final class PhoneNavigatorTests: XCTestCase {
  private let clock = ManualClock()
  private let pickup = LatLng(37.5, 127.0)
  private var source: FakeLocationSource!
  private var handoff: RecordingHandoff!
  private var nav: PhoneNavigator!
  private var events: [NavEvent] = []
  private var subscription: Subscription?

  override func setUp() async throws {
    source = FakeLocationSource(LatLng(37.51, 127.0))
    handoff = RecordingHandoff()
    nav = PhoneNavigator(location: source, handoff: handoff, clock: clock)
    events = []
    subscription = nav.events.subscribe { [weak self] in self?.events.append($0) }
  }

  override func tearDown() async throws {
    nav.stopGuidance()
    subscription?.cancel()
  }

  private var progressCount: Int { events.filter { if case .progress = $0 { true } else { false } }.count }

  func testStartGuidance_onlyTracks_mapsOpenAfterThePickupExists() async throws {
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    XCTAssertEqual([], handoff.navigatedTo, "서버에 픽업이 생기기 전에는 지도 앱을 열지 않아요")
    XCTAssertTrue(source.tracking)
    await clock.runCurrent()
    XCTAssertEqual(1, progressCount)
    guard case .progress(let location, let seconds, let meters, _) = events.first else { return XCTFail() }
    XCTAssertEqual(LatLng(37.51, 127.0), location)
    XCTAssertEqual(1_446, meters, accuracy: 3)
    XCTAssertEqual(207, seconds, accuracy: 1)

    await clock.advance(by: 3_001)
    XCTAssertEqual(2, progressCount)
  }

  func testArrival_isSentOnceWithinThirtyFiveMeters_thenTrackingStops() async throws {
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.runCurrent()
    source.here = LatLng(37.5002, 127.0)
    await clock.advance(by: 3_001)
    await clock.advance(by: 30_000)
    let arrivals = events.filter { if case .arrived = $0 { true } else { false } }
    XCTAssertEqual(1, arrivals.count)
    XCTAssertEqual(.arrived(atMillis: 3_000), arrivals.first)
    XCTAssertFalse(nav.isTracking)
    XCTAssertEqual(0, clock.pendingSleeps)
  }

  private func useEstimator(_ estimator: any RouteEstimator) {
    subscription?.cancel()
    nav = PhoneNavigator(location: source, handoff: handoff, estimator: estimator, clock: clock)
    subscription = nav.events.subscribe { [weak self] in self?.events.append($0) }
  }

  func testASlowFirstAnswer_isWaitedFor_thenTheNewestFixIsUsed() async throws {
    useEstimator(SlowEstimator(clock: clock, waits: [5_000]))
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.runCurrent()
    XCTAssertEqual(0, progressCount)

    let half = LatLng(37.505, 127.0)
    source.here = half
    await clock.advance(by: 5_001)
    XCTAssertEqual(1, progressCount)
    guard case .progress(let location, _, let meters, _) = events.first else { return XCTFail() }
    XCTAssertEqual(half, location)
    XCTAssertEqual(723, meters, accuracy: 5, "37.51 에서 물은 답을 반쯤 온 만큼 줄여 써요")
  }

  func testASlowRefresh_doesNotStopProgressOrArrival() async throws {
    let estimator = SlowEstimator(clock: clock, waits: [0, 8_000])
    useEstimator(estimator)
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.runCurrent()
    await clock.advance(by: 12_001)
    XCTAssertEqual(5, progressCount)

    source.here = LatLng(37.505, 127.0)
    await clock.advance(by: 6_000)
    XCTAssertEqual(2, estimator.calls)
    XCTAssertEqual(7, progressCount)

    source.here = LatLng(37.5002, 127.0)
    await clock.advance(by: 3_000)
    XCTAssertEqual(.arrived(atMillis: 21_000), events.last)
    XCTAssertFalse(nav.isTracking)
    await clock.runCurrent()
    XCTAssertEqual(0, clock.pendingSleeps, "도착하면 다시 묻기도 멈춰요")
  }

  func testStopGuidance_stopsPollingAndLocation() async throws {
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.runCurrent()
    nav.stopGuidance()
    await clock.advance(by: 30_000)
    XCTAssertEqual(1, progressCount)
    XCTAssertFalse(source.tracking)
  }

  func testHandOver_stopsTrackingAndOpensDestination() async throws {
    let destination = LatLng(37.56, 126.92)
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.runCurrent()
    try await nav.handOver(destination: destination, name: "식당", address: "")
    await clock.advance(by: 30_000)
    XCTAssertEqual([destination], handoff.navigatedTo)
    XCTAssertEqual(1, progressCount)
    XCTAssertFalse(source.tracking)
  }

  func testOpenNavi_opensDefaultMaps() throws {
    try nav.openNavi()
    XCTAssertEqual(1, handoff.defaultOpened)
  }

  func testPreview_withoutLocation_explainsWhy() async {
    source.here = nil
    do {
      _ = try await nav.preview(destination: pickup, name: "픽업")
      XCTFail("실패해야 해요")
    } catch {
      XCTAssertEqual("현재 위치를 알 수 없어요", error.localizedDescription)
    }
  }

  func testUnknownLocation_waitsWithoutReporting() async throws {
    source.here = nil
    try await nav.startGuidance(destination: pickup, name: "골목 앞", address: "")
    await clock.advance(by: 9_001)
    XCTAssertTrue(events.isEmpty)
    source.here = LatLng(37.51, 127.0)
    await clock.advance(by: 3_000)
    XCTAssertEqual(1, progressCount)
  }

  func testMapsLink_isAppleMapsDriving() {
    XCTAssertEqual("maps://?daddr=37.5,127.0&dirflg=d", MapsLinks.directions(to: pickup).absoluteString)
  }

  func testCoordinatorOnPhone_drivesWithoutDoorAndBoardsByHand() async throws {
    let repo = FakePickupRepository()
    let coordinator = PickupCoordinator(
      pickups: repo,
      history: FakePickupHistory(),
      navigator: nav,
      boardingSensor: ManualBoardingSensor(),
      messenger: PhoneMessenger(),
      clock: clock
    )
    try await coordinator.start(Fixtures.plan())
    await clock.runCurrent()
    XCTAssertEqual(1, repo.driverReports.count)
    coordinator.arriveNow()
    coordinator.confirmBoarded(.manual)
    await clock.runCurrent()
    XCTAssertEqual([.manual], repo.completed.map(\.boardingSource))
    coordinator.finish()
  }
}

@MainActor
final class PhoneMessengerTests: XCTestCase {
  @MainActor
  final class Presenter: MessagePresenter {
    var presented: [OutgoingText] = []

    func present(_ text: OutgoingText) {
      presented.append(text)
    }
  }

  private let link = "https://way.test/p/t1"

  func testDeparture_isHandedToTheDriverWithExactText() async throws {
    let presenter = Presenter()
    let messenger = PhoneMessenger(presenter: presenter)
    let text = PassengerText.departure(link: link, driverName: "김도윤", vehicle: FixedVehicleProfile.demo, pickupTitle: "골목 앞", arrivalAtMillis: seoulMillis("2026-11-09T09:50:00"))
    try await messenger.send(to: Fixtures.seoyeon, text: text)

    let outgoing = try XCTUnwrap(presenter.presented.first)
    XCTAssertEqual(Fixtures.seoyeon, outgoing.passenger)
    XCTAssertEqual(PickupTexts.departure(driverName: "김도윤", vehicleDescription: "흰색 아반떼", plateNumber: "12가 3456", pickupTitle: "골목 앞", arrivalAt: "09:50", link: link), outgoing.body)
    XCTAssertEqual(outgoing, messenger.pendingDeparture.value)

    messenger.departureHandled()
    XCTAssertNil(messenger.pendingDeparture.value)
  }

  func testEtaAndArrivingSoon_areOnlyRecorded() async throws {
    let presenter = Presenter()
    let messenger = PhoneMessenger(presenter: presenter)
    try await messenger.send(to: Fixtures.seoyeon, text: .etaChanged(link: link, beforeMillis: 0, afterMillis: 300_000))
    try await messenger.send(to: Fixtures.seoyeon, text: .arrivingSoon(link: link))
    XCTAssertTrue(presenter.presented.isEmpty)
    XCTAssertNil(messenger.pendingDeparture.value)
    XCTAssertEqual(2, messenger.recorded.count)
  }

  func testManualBoardingSensor_saysNoDoorSignal() {
    XCTAssertEqual(false, ManualBoardingSensor().available)
  }
}
