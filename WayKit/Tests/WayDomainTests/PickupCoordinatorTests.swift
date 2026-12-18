import XCTest
import WayDomain
import WayTestSupport

@MainActor
final class PickupCoordinatorTests: XCTestCase {
  private var h: CoordinatorHarness!

  override func setUp() async throws {
    h = CoordinatorHarness()
  }

  override func tearDown() async throws {
    h.coordinator.finish()
    h = nil
  }

  private var coordinator: PickupCoordinator { h.coordinator }
  private var repo: FakePickupRepository { h.repo }
  private var nav: FakeNavigator { h.nav }
  private var door: FakeBoardingSensor { h.door }
  private var messenger: FakePassengerMessenger { h.messenger }
  private var history: FakePickupHistory { h.history }

  private func withDestination() -> PickupPlan { Fixtures.plan(destination: Fixtures.destination) }

  private func progress(_ seconds: Int, _ meters: Int, _ arrival: Int64) -> NavEvent {
    .progress(location: nil, remainingSeconds: seconds, remainingMeters: meters, arrivalAtMillis: arrival)
  }

  private func progress(at location: LatLng, _ seconds: Int, _ meters: Int, _ arrival: Int64) -> NavEvent {
    .progress(location: location, remainingSeconds: seconds, remainingMeters: meters, arrivalAtMillis: arrival)
  }

  func testStart_createsSessionAndGuidesToPickupPoint() async throws {
    let state = try await coordinator.start(Fixtures.plan())
    XCTAssertEqual(1, repo.created.count)
    XCTAssertEqual(12 * 60_000, repo.created.first?.arrivalAtMillis)
    XCTAssertEqual(Fixtures.pickupLocation, nav.guidedTo)
    XCTAssertEqual(.driving, state.phase)
    XCTAssertTrue(coordinator.hasActivePickup)
  }

  func testStart_textsJoinLinkFromCar() async throws {
    let state = try await coordinator.start(Fixtures.plan())
    await h.runCurrent()

    XCTAssertEqual(1, messenger.sent.count)
    let (to, text) = messenger.sent[0]
    XCTAssertEqual(Fixtures.plan().passenger, to)
    guard case .departure(let link, let driverName, _, let pickupTitle, let arrival) = text else { return XCTFail("출발 문자가 아니에요: \(text)") }
    XCTAssertEqual(state.shareUrl, link)
    XCTAssertEqual(state.arrivalAtMillis, arrival)
    XCTAssertEqual("김도윤", driverName)
    XCTAssertEqual(Fixtures.plan().pickupPoint.description.title, pickupTitle)
  }

  func testEtaChangeAndArrivingSoon_areTextedFromCar_andToldToServer() async throws {
    let state = try await coordinator.start(Fixtures.plan())
    await h.runCurrent()

    nav.emit(progress(20 * 60, 3_000, 20 * 60_000))
    await h.runCurrent()
    XCTAssertEqual(.etaChanged(link: state.shareUrl, beforeMillis: 12 * 60_000, afterMillis: 20 * 60_000), messenger.sent.last?.text)
    XCTAssertEqual(1, repo.etaChanges.count)
    XCTAssertEqual(12 * 60_000, repo.etaChanges.first?.0)
    XCTAssertEqual(20 * 60_000, repo.etaChanges.first?.1)

    nav.emit(progress(4 * 60, 1_100, 20 * 60_000))
    await h.runCurrent()
    XCTAssertEqual(.arrivingSoon(link: state.shareUrl), messenger.sent.last?.text)
    XCTAssertEqual(1, repo.arrivingSoon.count)
    XCTAssertEqual(3, messenger.sent.count)
  }

  func testEventRightAfterStart_isNotLost() async throws {
    try await coordinator.start(Fixtures.plan())
    nav.emit(progress(4 * 60, 1_100, 12 * 60_000))
    await h.runCurrent()
    XCTAssertEqual([Int64(12 * 60_000)], repo.arrivingSoon)
  }

  func testWholePickup_textsAnnouncesWaitsOffersCallAndCompletes() async throws {
    try await coordinator.start(Fixtures.plan())

    repo.passenger.value = PassengerStatus(linkOpened: true, sharing: .sharing)
    await h.runCurrent()
    XCTAssertTrue(h.effects.contains { if case .announce(.linkChecked) = $0 { true } else { false } })

    nav.emit(progress(4 * 60, 1_100, 12 * 60_000))
    await h.runCurrent()
    XCTAssertEqual(1, repo.arrivingSoon.count)
    XCTAssertEqual([4 * 60], repo.driverReports)

    let arrivedAt = h.now
    nav.emit(.arrived(atMillis: arrivedAt))
    await h.runCurrent()
    XCTAssertEqual([arrivedAt], repo.arrivals)
    XCTAssertEqual([4 * 60, 0], repo.driverReports)
    XCTAssertEqual(.waiting, coordinator.state?.phase)

    await h.advance(by: 46_000)
    await h.runCurrent()
    XCTAssertEqual(1, h.effects.filter { if case .offerCall = $0 { true } else { false } }.count)

    door.boardings.send(h.now)
    await h.runCurrent()
    let state = try XCTUnwrap(coordinator.state)
    XCTAssertEqual(.boarded, state.phase)
    XCTAssertEqual(.door, state.boardingSource)
    XCTAssertEqual(1, repo.completed.count)
    XCTAssertEqual(0, nav.stopped)
    XCTAssertFalse(coordinator.hasActivePickup)
  }

  func testBoarding_withDestination_waitsForDriver_thenHandsOverOnce() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()

    door.boardings.send(h.now)
    await h.runCurrent()
    XCTAssertEqual(.boarded, coordinator.state?.phase)
    XCTAssertNil(nav.handedOverTo)
    XCTAssertEqual(0, nav.stopped)

    XCTAssertTrue(coordinator.continueToDestination())
    await h.runCurrent()
    XCTAssertEqual(Fixtures.destination.location, nav.handedOverTo)
    XCTAssertFalse(coordinator.continueToDestination())
    XCTAssertEqual(1, nav.handOvers)
  }

  func testBoarding_withDestination_handsOverByItselfFiveSecondsLater() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()

    await h.advance(by: 4_999)
    await h.runCurrent()
    XCTAssertNil(nav.handedOverTo)

    await h.advance(by: 2)
    await h.runCurrent()
    XCTAssertEqual(Fixtures.destination.location, nav.handedOverTo)
    XCTAssertEqual(1, nav.handOvers)
    XCTAssertNil(coordinator.state)
  }

  func testBoarding_withoutDestination_opensDefaultNaviFiveSecondsLater() async throws {
    try await coordinator.start(Fixtures.plan())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()
    XCTAssertEqual(0, nav.stopped)

    await h.advance(by: 4_999)
    await h.runCurrent()
    XCTAssertEqual(0, nav.naviOpened)
    XCTAssertEqual(0, nav.stopped)
    XCTAssertEqual(.boarded, coordinator.state?.phase)

    await h.advance(by: 2)
    await h.runCurrent()
    XCTAssertEqual(1, nav.stopped)
    XCTAssertEqual(1, nav.naviOpened)
    XCTAssertEqual(0, nav.handOvers)
    XCTAssertNil(coordinator.state)
  }

  func testConnectNow_handsOverAtOnce_andOnlyOnce() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()
    await h.advance(by: 1_000)

    coordinator.connectNext()
    await h.runCurrent()
    XCTAssertEqual(Fixtures.destination.location, nav.handedOverTo)
    XCTAssertNil(coordinator.state)
    await h.advance(by: 10_000)
    await h.runCurrent()
    XCTAssertEqual(1, nav.handOvers)
  }

  func testConnectNow_withoutDestination_opensNaviAtOnce() async throws {
    try await coordinator.start(Fixtures.plan())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()

    coordinator.connectNext()
    await h.runCurrent()
    XCTAssertEqual(1, nav.naviOpened)
    XCTAssertNil(coordinator.state)
    await h.advance(by: 10_000)
    await h.runCurrent()
    XCTAssertEqual(1, nav.naviOpened)
  }

  func testCancel_staysOnBoardedScreen_andClosingThenConnectsNothing() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()
    await h.advance(by: 2_000)

    coordinator.cancelNext()
    await h.runCurrent()
    XCTAssertEqual(true, coordinator.state?.nextCanceled)
    XCTAssertEqual("탑승을 확인했어요. 안내를 종료할게요.", coordinator.state?.lastAnnouncement?.announcement.text)
    XCTAssertEqual(0, nav.stopped)
    await h.advance(by: 10_000)
    await h.runCurrent()
    XCTAssertEqual(0, nav.handOvers)
    XCTAssertEqual(.boarded, coordinator.state?.phase)

    coordinator.finish()
    await h.runCurrent()
    XCTAssertEqual(1, nav.stopped)
    XCTAssertEqual(0, nav.handOvers)
    XCTAssertEqual(0, nav.naviOpened)
    XCTAssertNil(coordinator.state)
  }

  func testConnectAfterCancel_doesNothing() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()

    coordinator.cancelNext()
    coordinator.connectNext()
    await h.runCurrent()
    XCTAssertEqual(0, nav.handOvers)
    XCTAssertEqual(.boarded, coordinator.state?.phase)
  }

  func testBoarding_withDestination_estimatesArrivalThere() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    nav.route = RoutePreview(distanceMeters: 5_000, durationSeconds: 15 * 60)
    door.boardings.send(h.now)
    await h.runCurrent()

    let s = try XCTUnwrap(coordinator.state)
    XCTAssertEqual(Fixtures.destination.location, nav.previewed.last)
    XCTAssertEqual(15 * 60, s.destinationTripSeconds)
    XCTAssertEqual(h.now + 15 * 60_000, s.destinationArrivalAtMillis)
  }

  func testFinishBeforeCountdown_cancelsAutoHandOver_andLeavesNextPickupAlone() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()
    await h.advance(by: 3_000)
    coordinator.finish()
    await h.runCurrent()

    try await coordinator.start(Fixtures.plan())
    await h.runCurrent()
    await h.advance(by: 20_000)
    await h.runCurrent()
    XCTAssertEqual(1, nav.handOvers)
    XCTAssertTrue(coordinator.hasActivePickup)
  }

  func testFinish_afterBoardingWithPendingDestination_stillHandsOver() async throws {
    try await coordinator.start(withDestination())
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()

    coordinator.finish()
    await h.runCurrent()
    XCTAssertEqual(Fixtures.destination.location, nav.handedOverTo)
    XCTAssertNil(coordinator.state)
  }

  func testArrival_reportsLastCarPositionRightAway() async throws {
    try await coordinator.start(Fixtures.plan())
    let far = LatLng(37.5570, 126.9450)
    let near = LatLng(37.55671, 126.94205)
    nav.emit(progress(at: far, 60, 300, 12 * 60_000))
    await h.runCurrent()
    await h.advance(by: 2_000)
    nav.emit(progress(at: near, 3, 8, 12 * 60_000))
    await h.runCurrent()

    nav.emit(.arrived(atMillis: h.now))
    await h.runCurrent()

    XCTAssertEqual([far, near], repo.driverLocations)
    XCTAssertEqual(0, repo.driverReports.last)
    XCTAssertEqual(1, repo.arrivals.count)
  }

  func testArrivalWithoutAnyPosition_reportsPickupPoint() async throws {
    try await coordinator.start(Fixtures.plan())
    nav.emit(.arrived(atMillis: h.now))
    await h.runCurrent()
    XCTAssertEqual([Fixtures.pickupLocation], repo.driverLocations)
  }

  func testBoarding_savesRecordInAppNotOnServer() async throws {
    try await coordinator.start(Fixtures.plan())
    await h.advance(by: 30_000)
    coordinator.confirmBoarded(.manual)
    await h.runCurrent()

    XCTAssertEqual(1, history.saved.count)
    let record = try XCTUnwrap(history.saved.first)
    XCTAssertEqual(Fixtures.seoyeon, record.passenger)
    XCTAssertEqual(Fixtures.plan().pickupPoint, record.pickupPoint)
    XCTAssertTrue(record.boarded)
    XCTAssertEqual(h.now, record.endedAtMillis)
    XCTAssertEqual(1, repo.completed.count)
  }

  func testManualBoarding_completesWithoutDoor() async throws {
    try await coordinator.start(Fixtures.plan())
    coordinator.confirmBoarded(.manual)
    await h.runCurrent()
    XCTAssertEqual([.manual], repo.completed.map(\.boardingSource))
  }

  func testDoorAfterBoarding_doesNotCompleteTwice() async throws {
    try await coordinator.start(Fixtures.plan())
    coordinator.confirmBoarded(.manual)
    await h.runCurrent()
    door.boardings.send(h.now)
    await h.runCurrent()
    XCTAssertEqual(1, repo.completed.count)
  }

  func testFinish_clearsStateAndAllowsNextPickup() async throws {
    try await coordinator.start(Fixtures.plan())
    coordinator.confirmBoarded(.manual)
    await h.runCurrent()
    coordinator.finish()
    XCTAssertNil(coordinator.state)
    try await coordinator.start(Fixtures.plan())
    XCTAssertEqual(2, repo.created.count)
  }

  func testNavigationFailure_sendsNoTextAndLeavesNoPickup() async throws {
    nav.failGuidance = TestError("NAVI_ROUTE_SEARCH")
    do {
      try await coordinator.start(Fixtures.plan())
      XCTFail("실패해야 해요")
    } catch {
      XCTAssertEqual(TestError("NAVI_ROUTE_SEARCH"), error as? TestError)
    }
    XCTAssertTrue(repo.created.isEmpty)
    XCTAssertTrue(messenger.sent.isEmpty)
    XCTAssertNil(coordinator.state)
    XCTAssertFalse(coordinator.hasActivePickup)
    nav.failGuidance = nil
    try await coordinator.start(Fixtures.plan())
    XCTAssertEqual(1, repo.created.count)
  }

  func testServerFailure_stopsGuidanceAndLeavesNoPickup() async throws {
    repo.failCreate = FailState(code: 500, message: "서버 오류")
    do {
      try await coordinator.start(Fixtures.plan())
      XCTFail("실패해야 해요")
    } catch {}
    await h.runCurrent()
    XCTAssertEqual(1, nav.stopped)
    XCTAssertTrue(messenger.sent.isEmpty)
    XCTAssertNil(coordinator.state)
  }

  func testServerFailure_failsWithServerMessage() async throws {
    repo.failCreate = FailState(code: 500, message: "서버 오류")
    do {
      try await coordinator.start(Fixtures.plan())
      XCTFail("실패해야 해요")
    } catch {
      XCTAssertTrue(error is ApiFailure)
      XCTAssertEqual("서버 오류", error.localizedDescription)
    }
  }

  func testReportFailure_isPassedToOnError() async throws {
    try await coordinator.start(Fixtures.plan())
    repo.failReports = FailState(code: -1, message: "네트워크")
    coordinator.arriveNow()
    await h.runCurrent()
    XCTAssertTrue(h.errors.contains("정차 보고"))
    XCTAssertTrue(coordinator.hasActivePickup)
  }

  func testStart_whileActive_isRejected() async throws {
    try await coordinator.start(Fixtures.plan())
    do {
      try await coordinator.start(Fixtures.plan())
      XCTFail("거절해야 해요")
    } catch {
      XCTAssertEqual(.alreadyActive, error as? PickupCoordinatorError)
      XCTAssertEqual("이미 진행 중인 픽업이 있어요", error.localizedDescription)
    }
  }

  func testCancelWhileDriving_stopsGuidanceTellsServerAndLeavesNoRecord() async throws {
    try await coordinator.start(Fixtures.plan())
    await h.runCurrent()
    await h.advance(by: 30_000)

    coordinator.cancel()
    await h.runCurrent()

    XCTAssertEqual(1, nav.stopped)
    XCTAssertEqual([PickupOutcome(boarded: false, boardedAtMillis: nil, waitedSeconds: nil, pickupLocationChanges: 0, boardingSource: nil)], repo.completed)
    XCTAssertEqual(["p1"], repo.completedIds)
    XCTAssertTrue(history.saved.isEmpty)
    XCTAssertNil(coordinator.state)
    XCTAssertFalse(coordinator.hasActivePickup)
    XCTAssertTrue(h.errors.isEmpty)

    nav.emit(progress(4 * 60, 1_100, 12 * 60_000))
    coordinator.confirmBoarded(.manual)
    await h.advance(by: 60_000)
    XCTAssertTrue(repo.arrivingSoon.isEmpty)
    XCTAssertEqual(1, repo.completed.count)
    XCTAssertEqual(0, nav.handOvers)
    XCTAssertEqual(0, nav.naviOpened)
  }

  func testCancelWhileWaiting_reportsSecondsWaited() async throws {
    try await coordinator.start(Fixtures.plan())
    nav.emit(.arrived(atMillis: h.now))
    await h.runCurrent()
    await h.advance(by: 42_400)

    coordinator.cancel()
    await h.runCurrent()

    XCTAssertEqual(42, repo.completed.single?.waitedSeconds)
    XCTAssertEqual(false, repo.completed.single?.boarded)
    XCTAssertEqual(1, nav.stopped)
    XCTAssertTrue(history.saved.isEmpty)
  }

  func testCancel_thenNextPickupStartsCleanly() async throws {
    try await coordinator.start(Fixtures.plan())
    coordinator.cancel()
    let next = try await coordinator.start(Fixtures.plan())
    XCTAssertEqual("p2", next.id)
    XCTAssertTrue(coordinator.hasActivePickup)
  }

  func testCancelAfterBoarding_actsLikeFinish() async throws {
    try await coordinator.start(withDestination())
    coordinator.confirmBoarded(.manual)
    await h.runCurrent()

    coordinator.cancel()
    await h.runCurrent()

    XCTAssertEqual(Fixtures.destination.location, nav.handedOverTo)
    XCTAssertEqual(1, repo.completed.count)
    XCTAssertEqual(true, repo.completed.first?.boarded)
    XCTAssertEqual(1, history.saved.count)
    XCTAssertNil(coordinator.state)
  }

  func testCancelReportFailure_goesToOnError() async throws {
    try await coordinator.start(Fixtures.plan())
    repo.failReports = FailState(code: -1, message: "네트워크")
    coordinator.cancel()
    await h.runCurrent()
    XCTAssertEqual(["픽업 취소 보고"], h.errors)
    XCTAssertNil(coordinator.state)
  }

  func testCancel_withoutPickup_doesNothing() async {
    coordinator.cancel()
    await h.runCurrent()
    XCTAssertEqual(0, nav.stopped)
    XCTAssertTrue(repo.completed.isEmpty)
  }

  func testPassengerStreamFailure_isReported_andPickupGoesOn() async throws {
    try await coordinator.start(Fixtures.plan())
    await h.runCurrent()

    repo.passenger.fail(TestError("소켓 끊김"))
    await h.runCurrent()
    XCTAssertEqual(["동승자 상태"], h.errors)
    XCTAssertTrue(coordinator.hasActivePickup)

    nav.emit(progress(4 * 60, 1_100, 12 * 60_000))
    await h.runCurrent()
    XCTAssertEqual(1, repo.arrivingSoon.count)

    nav.emit(.arrived(atMillis: h.now))
    await h.advance(by: 46_000)
    XCTAssertEqual(true, coordinator.state?.callOffered)

    coordinator.confirmBoarded(.manual)
    await h.runCurrent()
    XCTAssertEqual(1, repo.completed.count)
  }

  func testEventsWhileServerCreatesPickup_areHandledAfterwards() async throws {
    repo.slowCreate = (h.clock, 1_000)
    let starting = Task { try await coordinator.start(Fixtures.plan()) }
    await h.runCurrent()
    XCTAssertNil(coordinator.state)

    nav.emit(progress(4 * 60, 1_100, 12 * 60_000))
    await h.advance(by: 1_001)
    _ = try await starting.value
    await h.runCurrent()

    XCTAssertEqual(1, repo.arrivingSoon.count)
    XCTAssertEqual(true, coordinator.state?.arrivingSoonSent)
  }

  func testSecondStartWhileFirstIsBeingCreated_isRejected() async throws {
    repo.slowCreate = (h.clock, 1_000)
    let first = Task { try await coordinator.start(Fixtures.plan()) }
    await h.runCurrent()
    do {
      try await coordinator.start(Fixtures.plan())
      XCTFail("거절해야 해요")
    } catch {
      XCTAssertEqual(.alreadyActive, error as? PickupCoordinatorError)
    }
    await h.advance(by: 1_001)
    _ = try await first.value
    XCTAssertEqual(1, repo.created.count)
  }

  func testCancelWhileServerCreatesPickup_dropsIt() async throws {
    repo.slowCreate = (h.clock, 1_000)
    let starting = Task { try await coordinator.start(Fixtures.plan()) }
    await h.runCurrent()

    coordinator.cancel()
    await h.advance(by: 1_001)
    do {
      _ = try await starting.value
      XCTFail("버려야 해요")
    } catch {
      XCTAssertEqual(.superseded, error as? PickupCoordinatorError)
    }
    await h.runCurrent()
    XCTAssertNil(coordinator.state)
    XCTAssertEqual(1, nav.stopped)
    XCTAssertTrue(messenger.sent.isEmpty)
    XCTAssertEqual([false], repo.completed.map(\.boarded))
  }
}

extension Array {
  var single: Element? { count == 1 ? first : nil }
}
