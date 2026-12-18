import XCTest
import WayDomain
import WayTestSupport

final class PickupRulesTests: XCTestCase {
  private let start = Fixtures.state()

  private func progress(_ remainingSeconds: Int, arrivalAt: Int64 = 12 * 60_000) -> PickupEvent {
    .nav(.progress(location: nil, remainingSeconds: remainingSeconds, remainingMeters: remainingSeconds * 5, arrivalAtMillis: arrivalAt))
  }

  private func reduceAll(_ state: PickupState, _ steps: (PickupEvent, Int64)...) -> (PickupState, [PickupEffect]) {
    var s = state
    var all: [PickupEffect] = []
    for (event, now) in steps {
      let t = PickupRules.reduce(s, event, nowMillis: now)
      s = t.state
      all += t.effects
    }
    return (s, all)
  }

  private func announced(_ effects: [PickupEffect]) -> [Announcement] {
    effects.compactMap { if case .announce(let a) = $0 { a } else { nil } }
  }

  func testArrivingSoon_sentOnceWhenFiveMinutesLeft() {
    let (state, effects) = reduceAll(start, (progress(6 * 60), 1_000), (progress(5 * 60), 2_000), (progress(4 * 60), 3_000))
    XCTAssertTrue(state.arrivingSoonSent)
    XCTAssertEqual(1, effects.filter { if case .notifyArrivingSoon = $0 { true } else { false } }.count)
    XCTAssertEqual(["서연 님에게 곧 도착한다고 알렸어요"], announced(effects).map(\.text))
  }

  func testArrivingSoon_notSentWhileFarAway() {
    let (state, effects) = reduceAll(start, (progress(11 * 60), 1_000))
    XCTAssertFalse(state.arrivingSoonSent)
    XCTAssertTrue(effects.isEmpty)
  }

  func testEtaChange_resentOnlyWhenMovedByThreshold() {
    let planned: Int64 = 12 * 60_000
    let small = planned + 2 * 60_000
    let big = planned + 4 * 60_000
    let (state, effects) = reduceAll(start, (progress(600, arrivalAt: small), 1_000), (progress(600, arrivalAt: big), 2_000))
    let notices = effects.filter { if case .notifyEtaChanged = $0 { true } else { false } }
    XCTAssertEqual([.notifyEtaChanged(previousArrivalAtMillis: planned, arrivalAtMillis: big)], notices)
    XCTAssertEqual(big, state.notifiedArrivalAtMillis)
    XCTAssertEqual(1, state.etaChangeNotices)
  }

  func testEtaChange_comparesWithLastNotifiedEta() {
    let planned: Int64 = 12 * 60_000
    let (_, effects) = reduceAll(start, (progress(700, arrivalAt: planned + 4 * 60_000), 1_000), (progress(600, arrivalAt: planned + 2 * 60_000), 2_000))
    XCTAssertEqual(1, effects.filter { if case .notifyEtaChanged = $0 { true } else { false } }.count)
  }

  func testLinkChecked_announcedOnFirstOpenOnly() {
    let opened = PickupEvent.passenger(PassengerStatus(linkOpened: true, sharing: .sharing))
    let (state, effects) = reduceAll(start, (opened, 1_000), (opened, 2_000))
    XCTAssertEqual(.sharing, state.passenger.sharing)
    let said = announced(effects)
    XCTAssertEqual(["서연 님이 픽업 위치를 확인했어요"], said.map(\.text))
    XCTAssertEqual(said.first, state.lastAnnouncement?.announcement)
  }

  func testPassengerLate_announcedOnceToDriver() {
    let opened = PickupEvent.passenger(PassengerStatus(linkOpened: true, sharing: .sharing))
    let late = PickupEvent.passenger(PassengerStatus(linkOpened: true, sharing: .sharing, late: true))
    let (state, effects) = reduceAll(start, (opened, 1_000), (late, 2_000), (late, 3_000))
    XCTAssertTrue(state.passenger.late)
    XCTAssertEqual(["서연 님이 픽업 위치를 확인했어요", "서연 님이 조금 늦는대요"], announced(effects).map(\.text))
  }

  func testLinkOpenedAndLateTogether_bothAnnounced() {
    let (_, effects) = reduceAll(start, (.passenger(PassengerStatus(linkOpened: true, late: true)), 1_000))
    XCTAssertEqual(2, announced(effects).count)
  }

  func testArrival_startsWaitTimerAndReportsIt() {
    let (state, effects) = reduceAll(start, (.nav(.arrived(atMillis: 100_000)), 100_000))
    XCTAssertEqual(.waiting, state.phase)
    XCTAssertEqual([.reportArrived(atMillis: 100_000)], effects)
    XCTAssertEqual(42_000, state.waitRemainingMillis(118_000))
    XCTAssertEqual(0, state.waitRemainingMillis(500_000))
  }

  func testCallOffer_onceWhenFifteenSecondsLeft() {
    let arrivedAt: Int64 = 100_000
    let (state, effects) = reduceAll(
      start,
      (.nav(.arrived(atMillis: arrivedAt)), arrivedAt),
      (.tick(nowMillis: arrivedAt + 44_500), arrivedAt + 44_500),
      (.tick(nowMillis: arrivedAt + 45_000), arrivedAt + 45_000),
      (.tick(nowMillis: arrivedAt + 50_000), arrivedAt + 50_000)
    )
    XCTAssertTrue(state.callOffered)
    let offers = effects.filter { if case .offerCall = $0 { true } else { false } }
    XCTAssertEqual(1, offers.count)
    XCTAssertEqual("서연 님이 아직 도착하지 않았어요. 전화를 걸까요?", offers.first?.announcement?.text)
    XCTAssertEqual(arrivedAt + 45_000, state.lastAnnouncement?.atMillis)
  }

  func testCallOffer_neverWhileDriving() {
    let (state, effects) = reduceAll(start, (.tick(nowMillis: 10 * 60_000), 10 * 60_000))
    XCTAssertFalse(state.callOffered)
    XCTAssertTrue(effects.isEmpty)
  }

  func testProgressAfterArrival_isIgnored() {
    let (state, effects) = reduceAll(start, (.nav(.arrived(atMillis: 100_000)), 100_000), (progress(4 * 60), 101_000))
    XCTAssertEqual(0, state.remainingSeconds)
    XCTAssertFalse(state.arrivingSoonSent)
    XCTAssertEqual(1, effects.count)
  }

  func testBoardingWhileWaiting_completesWithWaitedSeconds() {
    let (state, effects) = reduceAll(start, (.nav(.arrived(atMillis: 100_000)), 100_000), (.boarded(atMillis: 138_000, source: .door), 138_000))
    XCTAssertEqual(.boarded, state.phase)
    XCTAssertEqual(38, state.waitedSeconds)
    let outcome = effects.compactMap { if case .complete(let o) = $0 { o } else { nil } }.first
    XCTAssertEqual(PickupOutcome(boarded: true, boardedAtMillis: 138_000, waitedSeconds: 38, pickupLocationChanges: 0, boardingSource: .door), outcome)
    XCTAssertEqual(["탑승을 확인했어요. 5초 뒤 기본 내비로 연결할게요."], announced(effects).map(\.text))
  }

  func testBoarding_withDestination_saysDestinationGuidanceFollows() {
    var withDestination = start
    withDestination.plan.destination = Fixtures.destination
    let (state, effects) = reduceAll(withDestination, (.boarded(atMillis: 60_000, source: .door), 60_000))
    let said = "탑승을 확인했어요. 5초 뒤 연남동 00 식당으로 안내를 시작할게요."
    XCTAssertEqual([said], announced(effects).map(\.text))
    XCTAssertEqual(said, state.lastAnnouncement?.announcement.text)
  }

  func testBoardingBeforeArrival_alsoCompletes() {
    let (state, effects) = reduceAll(start, (.boarded(atMillis: 60_000, source: .door), 60_000))
    XCTAssertEqual(.boarded, state.phase)
    let outcome = effects.compactMap { if case .complete(let o) = $0 { o } else { nil } }.first
    XCTAssertNotNil(outcome)
    XCTAssertNil(outcome?.waitedSeconds)
  }

  func testAfterBoarding_nothingChanges() {
    let (boarded, _) = reduceAll(start, (.boarded(atMillis: 60_000, source: .manual), 60_000))
    let (state, effects) = reduceAll(
      boarded,
      (.boarded(atMillis: 70_000, source: .door), 70_000),
      (.nav(.arrived(atMillis: 80_000)), 80_000),
      (.passenger(PassengerStatus(linkOpened: true)), 90_000)
    )
    XCTAssertEqual(boarded, state)
    XCTAssertTrue(effects.isEmpty)
  }

  func testTurn_isKeptWhileDriving_andDroppedAfterArrival() {
    let turn = TurnInstruction(kind: .right, distanceMeters: 300, road: "성산로")
    let driving = PickupRules.reduce(Fixtures.state(), .nav(.turn(turn)), nowMillis: 1_000).state
    XCTAssertEqual(turn, driving.nextTurn)
    let stopped = PickupRules.reduce(driving, .nav(.arrived(atMillis: 2_000)), nowMillis: 2_000).state
    XCTAssertNil(stopped.nextTurn)
    let late = PickupRules.reduce(stopped, .nav(.turn(turn)), nowMillis: 3_000).state
    XCTAssertNil(late.nextTurn)
  }
}

final class PickupRecordsTests: XCTestCase {
  private let outcome = PickupOutcome(boarded: true, boardedAtMillis: 900, waitedSeconds: 38, pickupLocationChanges: 0, boardingSource: .door)

  private func record(_ id: String, passenger: Contact = Fixtures.seoyeon, title: String = "신촌 XX 빌라 골목 입구 앞") -> PickupRecord {
    var state = Fixtures.state()
    state.id = id
    var r = PickupRecords.of(state, outcome, endedAtMillis: 1_000)
    r.passenger = passenger
    r.pickupPoint.description = LocationDescription(title: title, detail: "신촌로 · 도로 북쪽 인도")
    return r
  }

  func testOf_keepsWhoAndWhereFromPlan() {
    let r = PickupRecords.of(Fixtures.state(), outcome, endedAtMillis: 1_000)
    XCTAssertEqual("p1", r.id)
    XCTAssertEqual(Fixtures.seoyeon, r.passenger)
    XCTAssertEqual(Fixtures.plan().pickupPoint, r.pickupPoint)
    XCTAssertEqual(38, r.waitedSeconds)
    XCTAssertEqual(1_000, r.endedAtMillis)
  }

  func testAdd_samePersonSamePlace_keepsOnlyNewest() {
    let old = record("old")
    let other = record("other", passenger: Contact(id: "c2", name: "김민준", phone: "01000005678"))
    let elsewhere = record("elsewhere", title: "현대백화점 신촌점 정문 앞")
    let again = record("again", passenger: Contact(id: "c1", name: "이서연", phone: "010-0000-1234"))
    XCTAssertEqual(["again", "other", "elsewhere"], PickupRecords.add([old, other, elsewhere], again).map(\.id))
  }

  func testAdd_keepsAtMostMax() {
    let many = (1...5).map { record("r\($0)", title: "장소 \($0)") }
    XCTAssertEqual(["new", "r1", "r2"], PickupRecords.add(many, record("new"), max: 3).map(\.id))
  }
}

final class StopRestrictionRulesTests: XCTestCase {
  private let busStopAt = LatLng(37.556783, 126.942649)
  private lazy var busStop = RestrictedZone(
    id: "bus-stop",
    name: "버스정류장",
    rule: "절대 주정차 금지 · 상시",
    path: [Geo.offset(busStopAt, east: -20, north: 0), Geo.offset(busStopAt, east: 20, north: 0)],
    radiusMeters: 12
  )
  private let curbAt = LatLng(37.5562, 126.9420)
  private lazy var curb = RestrictedZone(
    id: "south-curb",
    name: "신촌로 남쪽 길가",
    rule: "주정차 금지 · 평일 07:00~22:00",
    path: [Geo.offset(curbAt, east: -30, north: 0), Geo.offset(curbAt, east: 30, north: 0)],
    radiusMeters: 6,
    schedule: ZoneSchedule(days: Set(DayOfWeek.allCases.filter { $0 < .saturday }), startMinute: 7 * 60, endMinute: 22 * 60)
  )
  private var zones: [RestrictedZone] { [busStop, curb] }

  func testAlwaysZone_isRestrictedAnyTime() {
    XCTAssertEqual(.noStopping(busStop), StopRestrictionRules.check(busStopAt, arrivalAtMillis: seoulMillis("2026-11-14T23:30:00"), zones: zones))
  }

  func testOutsideRadius_isNotFound() {
    let nearby = Geo.offset(busStopAt, east: 0, north: 30)
    XCTAssertEqual(.notFound, StopRestrictionRules.check(nearby, arrivalAtMillis: seoulMillis("2026-11-09T09:50:00"), zones: zones))
  }

  func testTimedZone_followsArrivalTimeInKorea() {
    XCTAssertEqual(.noStopping(curb), StopRestrictionRules.check(curbAt, arrivalAtMillis: seoulMillis("2026-11-09T09:50:00"), zones: zones))
    XCTAssertEqual(.notFound, StopRestrictionRules.check(curbAt, arrivalAtMillis: seoulMillis("2026-11-09T22:30:00"), zones: zones))
    XCTAssertEqual(.notFound, StopRestrictionRules.check(curbAt, arrivalAtMillis: seoulMillis("2026-11-14T09:50:00"), zones: zones))
  }

  func testDayNumbers_startOnMonday() {
    XCTAssertEqual(.monday, ZonedTime(epochMillis: seoulMillis("2026-11-09T00:00:00"), timeZone: .seoul).dayOfWeek)
    XCTAssertEqual(.sunday, ZonedTime(epochMillis: seoulMillis("2026-11-15T23:59:00"), timeZone: .seoul).dayOfWeek)
    XCTAssertEqual(1, DayOfWeek.monday.rawValue)
    XCTAssertEqual(7, DayOfWeek.sunday.rawValue)
  }
}

@MainActor
final class CheckPickupPointUseCaseTests: XCTestCase {
  private let villa = Place(id: "v", name: "신촌 XX 빌라", address: "서울 서대문구", location: LatLng(37.55581, 126.93900))

  private func zoneAt(_ at: LatLng, schedule: ZoneSchedule? = nil) -> RestrictedZone {
    RestrictedZone(
      id: "z",
      name: "버스정류장",
      rule: "절대 주정차 금지",
      path: [Geo.offset(at, east: -10, north: 0), Geo.offset(at, east: 10, north: 0)],
      radiusMeters: 8,
      schedule: schedule
    )
  }

  private func useCase(_ restrictions: FakeStopRestrictionRepository, _ navigator: FakeNavigator, now: Int64) -> CheckPickupPointUseCase {
    CheckPickupPointUseCase(places: FakePlaceRepository(), restrictions: restrictions, navigator: navigator, clock: ManualClock(startMillis: now))
  }

  func testCheck_describesPointMeasuresDistanceAndUsesArrivalTime() async throws {
    let pin = Geo.offset(villa.location, east: 0, north: -40)
    let restrictions = FakeStopRestrictionRepository()
    let check = try await useCase(restrictions, FakeNavigator(route: RoutePreview(distanceMeters: 12_400, durationSeconds: 40 * 60)), now: 1_000)(pin, place: villa)
    XCTAssertEqual("골목 입구 앞", check.point.description.title)
    XCTAssertEqual(40, check.point.distanceFromPlaceMeters)
    XCTAssertEqual(1_000 + 40 * 60_000, check.arrivalAtMillis)
    XCTAssertEqual([pin], restrictions.asked)
    XCTAssertEqual(.notFound, check.restriction)
    XCTAssertTrue(check.canConfirm)
  }

  func testRestriction_isJudgedAtArrivalTimeNotNow() async throws {
    let thursdayMorning = ZoneSchedule(days: [.thursday], startMinute: 9 * 60 + 30, endMinute: 10 * 60)
    let pin = villa.location
    let restrictions = FakeStopRestrictionRepository([zoneAt(pin, schedule: thursdayMorning)])
    let check = try await useCase(restrictions, FakeNavigator(route: RoutePreview(distanceMeters: 12_400, durationSeconds: 40 * 60)), now: 1_000)(pin, place: nil)
    guard case .noStopping = check.restriction else { return XCTFail("정차 금지여야 해요: \(check.restriction)") }
  }

  func testNoStoppingZone_cannotBeConfirmed() async throws {
    let restrictions = FakeStopRestrictionRepository([zoneAt(villa.location)])
    let check = try await useCase(restrictions, FakeNavigator(), now: 0)(villa.location, place: nil)
    XCTAssertFalse(check.canConfirm)
    XCTAssertNil(check.point.distanceFromPlaceMeters)
  }

  func testZoneLookupFailure_failsTheCheck() async {
    let restrictions = FakeStopRestrictionRepository()
    restrictions.failure = FailState(code: -1, message: "네트워크 연결을 확인하고 다시 시도해 주세요.")
    do {
      _ = try await useCase(restrictions, FakeNavigator(), now: 0)(villa.location, place: nil)
      XCTFail("실패해야 해요")
    } catch {
      XCTAssertEqual("네트워크 연결을 확인하고 다시 시도해 주세요.", error.localizedDescription)
    }
  }
}
