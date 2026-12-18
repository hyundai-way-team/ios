import Foundation
import XCTest
import WayCarScreens
import WayData
import WayDomain
import WayTestSupport

@MainActor
final class RecordingHost: CarScreenHost {
  enum Call: Equatable {
    case home(CarHomeContent)
    case push(CarInfoContent)
    case update(CarInfoContent)
    case pickup(CarInfoContent)
    case popToHome
    case alert(CarAlertContent)
    case dismissAlert
    case open(URL)
  }

  var calls: [Call] = []

  var lastHome: CarHomeContent? {
    for call in calls.reversed() { if case .home(let c) = call { return c } }
    return nil
  }

  var info: CarInfoContent? {
    for call in calls.reversed() {
      switch call {
      case .push(let c), .update(let c), .pickup(let c): return c
      case .popToHome: return nil
      default: continue
      }
    }
    return nil
  }

  var updates: Int { calls.filter { if case .update = $0 { true } else { false } }.count }

  func showHome(_ content: CarHomeContent) { calls.append(.home(content)) }
  func pushInfo(_ content: CarInfoContent) { calls.append(.push(content)) }
  func updateInfo(_ content: CarInfoContent) { calls.append(.update(content)) }
  func showPickup(_ content: CarInfoContent) { calls.append(.pickup(content)) }
  func popToHome() { calls.append(.popToHome) }
  func presentAlert(_ content: CarAlertContent) { calls.append(.alert(content)) }
  func dismissAlert() { calls.append(.dismissAlert) }
  func open(_ url: URL) { calls.append(.open(url)) }
}

extension CarInfoContent {
  var buttonTitles: [String] { buttons.map(\.title) }

  func detail(_ title: String) -> String? { items.first { $0.title == title }?.detail }
}

@MainActor
final class CarSessionTests: XCTestCase {
  private var h: CoordinatorHarness!
  private var restrictions: FakeStopRestrictionRepository!
  private var host: RecordingHost!
  private var preparedCandidate: PickupCandidate?
  private var session: CarSession!

  private let seoyeon = Fixtures.seoyeon
  private let minjun = Contact(id: "c-minjun", name: "김민준", phone: "01000005678")
  private let villa = Place(id: "villa", name: "신촌 XX 빌라", address: "서울", location: LatLng(37.55581, 126.93900))
  private let demo = PickupCandidate(passenger: Contact(id: "c-jiho", name: "박지호", phone: "01000009012"), place: nil, pickupPoint: LatLng(37.5567, 126.942))

  override func setUp() async throws {
    h = CoordinatorHarness()
    restrictions = FakeStopRestrictionRepository()
    host = RecordingHost()
    preparedCandidate = PickupCandidate(passenger: seoyeon, place: villa, pickupPoint: Fixtures.pickupLocation, destination: Fixtures.destination)
    session = makeSession(demo: demo)
  }

  override func tearDown() async throws {
    session.detach()
    h.coordinator.finish()
  }

  private func makeSession(demo: PickupCandidate?, vehicleReady: @escaping @MainActor () -> Bool = { true }) -> CarSession {
    CarSession(
      coordinator: h.coordinator,
      history: h.history,
      checkPoint: CheckPickupPointUseCase(places: FakePlaceRepository(), restrictions: restrictions, navigator: h.nav, clock: h.clock),
      vehicles: FixedVehicleProfile(),
      prepared: { [weak self] in self?.preparedCandidate },
      demo: demo,
      vehicleReady: vehicleReady,
      clock: h.clock
    )
  }

  private var pushes: Int { host.calls.filter { if case .push = $0 { true } else { false } }.count }

  private var opened: [URL] { host.calls.compactMap { if case .open(let url) = $0 { url } else { nil } } }

  private func record(_ id: String, _ passenger: Contact, title: String, endedAt: Int64) -> PickupRecord {
    PickupRecord(
      id: id,
      passenger: passenger,
      place: nil,
      pickupPoint: PickupPoint(location: Fixtures.pickupLocation, description: LocationDescription(title: title, detail: ""), distanceFromPlaceMeters: nil),
      boarded: true,
      pickupLocationChanges: 0,
      waitedSeconds: nil,
      endedAtMillis: endedAt
    )
  }

  private func startPrepared() async {
    await session.attach(host)
    await session.select("prepared")
    await session.perform(.start)
    await h.runCurrent()
  }

  func testHome_listsPreparedThenRecentNewestFirstThenDemo() async {
    h.history.saved = [record("old", minjun, title: "현대백화점 정문 앞", endedAt: 1), record("new", seoyeon, title: "골목 입구 앞", endedAt: 2)]
    await session.attach(host)
    let home = try! XCTUnwrap(host.lastHome)
    XCTAssertEqual(["준비한 픽업", "최근 픽업", "데모"], home.sections.map(\.title))
    XCTAssertEqual(["prepared", "history-new", "history-old", "demo"], home.items.map(\.id))
    XCTAssertEqual("서연 님 데리러 가기", home.items[0].text)
    XCTAssertEqual("골목 입구 앞", home.items[1].detail)
  }

  func testHome_withoutAnything_saysSoWithoutSendingDriverToPhone() async {
    preparedCandidate = nil
    session = makeSession(demo: nil)
    await session.attach(host)
    let home = try! XCTUnwrap(host.lastHome)
    XCTAssertTrue(home.items.isEmpty)
    XCTAssertEqual("준비한 픽업이 없어요", home.emptyTitle)
    XCTAssertEqual("지난 픽업도 아직 없어요", home.emptySubtitle)
  }

  func testQuickSecondTap_whileConfirmOpens_isIgnored() async throws {
    let session = try XCTUnwrap(self.session)
    await session.attach(host)
    async let first: Void = session.select("prepared")
    async let second: Void = session.select("demo")
    _ = await (first, second)
    XCTAssertEqual(1, pushes, "첫 화면 위에는 확인 화면 하나만 올려요")
    guard case .confirm = session.screen else { return XCTFail("먼저 누른 픽업의 확인 화면이어야 해요") }

    session.didReturnHome()
    await session.select("demo")
    XCTAssertEqual(2, pushes, "첫 화면으로 돌아온 뒤에는 다시 고를 수 있어요")
  }

  func testConfirm_showsWhoWhereVerdictAndMinutes() async throws {
    h.nav.route = RoutePreview(distanceMeters: 4_000, durationSeconds: 12 * 60 + 5)
    await session.attach(host)
    await session.select("prepared")
    guard case .push(let loading) = host.calls[1] else { return XCTFail("확인 화면을 먼저 올려야 해요") }
    XCTAssertEqual([], loading.buttons)

    let confirm = try XCTUnwrap(host.info)
    XCTAssertEqual("서연 님 픽업", confirm.title)
    XCTAssertEqual("서연 님", confirm.detail("동승자"))
    XCTAssertEqual("골목 입구 앞", confirm.detail("픽업 위치"))
    XCTAssertEqual("약 13분 · \(TimeText.hhmm(Int64(12 * 60 + 5) * 1000)) 도착", confirm.detail("도착 예정"))
    XCTAssertEqual("도착 시각에 정차할 수 있어요", confirm.detail("정차"))
    XCTAssertEqual("연남동 00 식당", confirm.detail("목적지"))
    XCTAssertEqual(["출발"], confirm.buttonTitles)
    XCTAssertEqual(.confirm(preparedCandidate!), session.screen)
  }

  func testBlockedPoint_cannotStart_andSaysWhy() async throws {
    restrictions.zones = [
      RestrictedZone(
        id: "bus",
        name: "버스정류장",
        rule: "절대 주정차 금지 · 상시",
        path: [Geo.offset(Fixtures.pickupLocation, east: -10, north: 0), Geo.offset(Fixtures.pickupLocation, east: 10, north: 0)],
        radiusMeters: 8
      )
    ]
    await session.attach(host)
    await session.select("prepared")
    let confirm = try XCTUnwrap(host.info)
    XCTAssertEqual([], confirm.buttonTitles)
    XCTAssertEqual("도착 시각에 버스정류장 정차 금지예요 · 절대 주정차 금지 · 상시", confirm.detail("정차 금지"))
    XCTAssertFalse(confirm.items.contains { $0.detail.contains("휴대폰") }, "차 화면은 휴대폰을 보라고 하지 않아요")
    await session.perform(.start)
    XCTAssertTrue(h.repo.created.isEmpty)
  }

  func testWithoutVehicle_cannotStart_andSaysWhy() async throws {
    session = makeSession(demo: demo, vehicleReady: { false })
    await session.attach(host)
    await session.select("prepared")
    let confirm = try XCTUnwrap(host.info)
    XCTAssertEqual([], confirm.buttonTitles)
    XCTAssertEqual("출발 문자에 넣을 차 정보가 없어요", confirm.detail("차 정보"))
    await session.perform(.start)
    XCTAssertTrue(h.repo.created.isEmpty)
  }

  func testCheckFailure_offersRetry() async throws {
    restrictions.failure = FailState(code: -1, message: "네트워크 연결을 확인하고 다시 시도해 주세요.")
    await session.attach(host)
    await session.select("prepared")
    XCTAssertEqual(["다시 확인"], host.info?.buttonTitles)
    XCTAssertEqual("네트워크 연결을 확인하고 다시 시도해 주세요.", host.info?.detail("확인하지 못했어요"))

    restrictions.failure = nil
    await session.perform(.retryCheck)
    XCTAssertEqual(["출발"], host.info?.buttonTitles)
  }

  func testStart_beginsPickupAndShowsPickupScreen() async throws {
    await startPrepared()
    XCTAssertEqual(1, h.repo.created.count)
    XCTAssertEqual(Fixtures.destination, h.repo.created.first?.plan.destination)
    XCTAssertEqual("김도윤", h.repo.created.first?.plan.vehicle.driverName)
    XCTAssertEqual(Fixtures.pickupLocation, h.nav.guidedTo)
    XCTAssertEqual([MapsLinks.directions(to: Fixtures.pickupLocation)], opened, "픽업이 생긴 뒤 Apple 지도에 길안내를 넘겨요")
    XCTAssertEqual(.pickup, session.screen)
    guard case .pickup(let pickup) = host.calls.last else { return XCTFail("픽업 화면이어야 해요") }
    XCTAssertEqual("서연 님에게 가는 중", pickup.title)
    XCTAssertEqual(["도착했어요", "탑승 완료", "픽업 취소"], pickup.buttonTitles)
    XCTAssertEqual("아직 링크를 열지 않았어요", pickup.detail("동승자"))
    XCTAssertEqual("약 12분", pickup.detail("남은 시간"))
    XCTAssertEqual(TimeText.hhmm(12 * 60_000), pickup.detail("도착 예정"))
  }

  func testStartFailure_staysOnConfirmWithReason() async throws {
    h.repo.failCreate = FailState(code: 503, message: "지금은 픽업을 만들 수 없어요")
    await session.attach(host)
    await session.select("prepared")
    await session.perform(.start)
    XCTAssertEqual("출발하지 못했어요. 지금은 픽업을 만들 수 없어요", host.info?.detail("확인하지 못했어요"))
    XCTAssertNotEqual(.pickup, session.screen)
    XCTAssertEqual([], opened, "픽업을 못 만들었으면 지도 앱을 열지 않아요")
  }

  func testDemo_withoutDirections_neverOpensMaps() async throws {
    session = CarSession(
      coordinator: h.coordinator,
      history: h.history,
      checkPoint: CheckPickupPointUseCase(places: FakePlaceRepository(), restrictions: restrictions, navigator: h.nav, clock: h.clock),
      vehicles: FixedVehicleProfile(),
      prepared: { [weak self] in self?.preparedCandidate },
      demo: demo,
      directions: nil,
      clock: h.clock
    )
    await startPrepared()
    XCTAssertEqual(.pickup, session.screen)
    XCTAssertEqual([], opened)
  }

  func testDirections_getThePickupPointAndItsName_soTheAppCanChooseTmap() async throws {
    var asked: [(LatLng, String)] = []
    session = CarSession(
      coordinator: h.coordinator,
      history: h.history,
      checkPoint: CheckPickupPointUseCase(places: FakePlaceRepository(), restrictions: restrictions, navigator: h.nav, clock: h.clock),
      vehicles: FixedVehicleProfile(),
      prepared: { [weak self] in self?.preparedCandidate },
      demo: demo,
      directions: { location, name in
        asked.append((location, name))
        return URL(string: "tmap://?rGoName=x")!
      },
      clock: h.clock
    )
    await startPrepared()
    let title = try XCTUnwrap(h.repo.created.first?.plan.pickupPoint.description.title)
    XCTAssertEqual(1, asked.count)
    XCTAssertEqual(Fixtures.pickupLocation, asked.first?.0)
    XCTAssertEqual(title, asked.first?.1)
    XCTAssertEqual([URL(string: "tmap://?rGoName=x")!], opened)
  }

  func testPickupScreen_refreshesOnlyOnMeaningfulChanges_atMostEveryTenSeconds() async throws {
    await startPrepared()
    let before = host.updates

    h.nav.emit(.progress(location: nil, remainingSeconds: 11 * 60 + 50, remainingMeters: 3_900, arrivalAtMillis: 12 * 60_000))
    XCTAssertEqual(before, host.updates, "같은 분이면 다시 그리지 않아요")

    h.repo.passenger.value = PassengerStatus(linkOpened: true, sharing: .sharing)
    await h.runCurrent()
    XCTAssertEqual(before, host.updates, "10초가 지나기 전에는 다시 그리지 않아요")

    await h.advance(by: 10_001)
    await h.runCurrent()
    XCTAssertEqual(before + 1, host.updates)
    XCTAssertEqual("위치 공유 중", host.info?.detail("동승자"))

    h.nav.emit(.arrived(atMillis: h.now))
    XCTAssertEqual(before + 2, host.updates, "단계가 바뀌면 바로 그려요")
    XCTAssertEqual("서연 님을 기다리는 중", host.info?.title)
  }

  func testPickupScreen_remainingMinutesFollowTheDrive_evenWhenArrivalStaysTheSame() async throws {
    await startPrepared()
    XCTAssertEqual("약 12분", host.info?.detail("남은 시간"))
    let arrival: Int64 = 12 * 60_000
    var updatesBefore = host.updates
    for _ in 0..<100 {
      await h.advance(by: 3_000)
      let remaining = Int((arrival - h.now) / 1000)
      h.nav.emit(.progress(location: nil, remainingSeconds: remaining, remainingMeters: remaining * 5, arrivalAtMillis: arrival))
      await h.runCurrent()
      if h.now == 60_000 {
        XCTAssertEqual("약 11분", host.info?.detail("남은 시간"))
        XCTAssertEqual(updatesBefore + 1, host.updates, "남은 시간은 분이 바뀔 때만 다시 그려요")
        updatesBefore = host.updates
      }
    }
    await h.advance(by: 10_000)
    await h.runCurrent()
    XCTAssertEqual(Int((arrival - 300_000) / 1000), h.coordinator.state?.remainingSeconds)
    XCTAssertEqual("약 7분", host.info?.detail("남은 시간"))
    XCTAssertEqual(TimeText.hhmm(arrival), host.info?.detail("도착 예정"))
    XCTAssertLessThanOrEqual(host.updates - updatesBefore, 4, "5분 동안 분이 바뀐 만큼만 그려요")
  }

  func testWaiting_showsEndTimeNotCountdown_andOffersCallWhenDue() async throws {
    await startPrepared()
    let arrivedAt = h.now
    await session.perform(.arrived)
    let waiting = try XCTUnwrap(host.info)
    XCTAssertEqual("\(TimeText.hhmmss(arrivedAt + 60_000))까지 기다려요", waiting.detail("대기"))
    XCTAssertEqual(["탑승 완료", "픽업 취소"], waiting.buttonTitles)

    let updates = host.updates
    await h.advance(by: 30_000)
    XCTAssertEqual(updates, host.updates, "기다리는 동안 초마다 다시 그리지 않아요")

    await h.advance(by: 16_000)
    await h.runCurrent()
    XCTAssertEqual(["전화하기", "탑승 완료", "픽업 취소"], host.info?.buttonTitles)
    await session.perform(.call)
    XCTAssertEqual(.open(URL(string: "tel:01000001234")!), host.calls.last)
  }

  func testBoarded_offersDestination_thenConnectsByItselfAndGoesHome() async throws {
    await startPrepared()
    await session.perform(.boarded)
    await h.runCurrent()
    let boarded = try XCTUnwrap(host.info)
    XCTAssertEqual("서연 님 탑승 완료", boarded.title)
    XCTAssertEqual(["목적지 안내", "끝내기"], boarded.buttonTitles)
    XCTAssertEqual([.manual], h.repo.completed.map(\.boardingSource))

    await h.advance(by: 5_001)
    await h.runCurrent()
    XCTAssertEqual(Fixtures.destination.location, h.nav.handedOverTo)
    XCTAssertEqual(.home, session.screen)
    XCTAssertEqual(.popToHome, host.calls.last { if case .popToHome = $0 { true } else { false } })
    XCTAssertFalse(host.lastHome?.items.contains { $0.target == .activePickup } ?? true)
  }

  func testDestinationButton_handsOverAtOnce() async throws {
    await startPrepared()
    await session.perform(.boarded)
    await session.perform(.continueToDestination)
    await h.runCurrent()
    XCTAssertEqual(1, h.nav.handOvers)
    XCTAssertEqual(.home, session.screen)
    await h.advance(by: 10_000)
    XCTAssertEqual(1, h.nav.handOvers)
  }

  func testCancel_asksFirst_thenTellsServerAndGoesHome() async throws {
    await startPrepared()
    await session.perform(.cancelPickup)
    guard case .alert(let alert) = host.calls.last else { return XCTFail("먼저 물어봐야 해요") }
    XCTAssertEqual("서연 님 픽업을 취소할까요?", alert.title)
    XCTAssertEqual(["취소하기", "계속하기"], alert.buttons.map(\.title))

    await session.perform(.keepPickup)
    XCTAssertEqual(.dismissAlert, host.calls.last)
    XCTAssertTrue(h.coordinator.hasActivePickup)

    await session.perform(.cancelPickup)
    await session.perform(.confirmCancel)
    await h.runCurrent()
    XCTAssertFalse(h.coordinator.hasActivePickup)
    XCTAssertEqual([false], h.repo.completed.map(\.boarded))
    XCTAssertEqual(1, h.nav.stopped)
    XCTAssertEqual(.home, session.screen)
    XCTAssertTrue(host.calls.contains(.popToHome))
  }

  func testActivePickup_isListedOnHome_andReopens() async throws {
    await startPrepared()
    session.didReturnHome()
    await session.reloadHome()
    XCTAssertEqual("active", host.lastHome?.items.first?.id)
    await session.select("active")
    XCTAssertEqual(.pickup, session.screen)
    guard case .pickup = host.calls.last else { return XCTFail("픽업 화면을 다시 보여야 해요") }
  }

  func testReattach_duringPickup_goesStraightToPickupScreen() async throws {
    await startPrepared()
    session.detach()
    let again = RecordingHost()
    await session.attach(again)
    XCTAssertEqual("active", again.lastHome?.items.first?.id, "새로 붙은 차 화면에도 첫 화면 목록을 그려야 해요")
    XCTAssertEqual(.pickup, session.screen)
    guard case .pickup = again.calls.last else { return XCTFail("픽업 화면이어야 해요") }
  }

  func testAnnouncements_areSpokenFromEffects() async throws {
    var spoken: [String] = []
    let relay = AnnouncementRelay(coordinator: h.coordinator) { spoken.append($0) }
    defer { relay.stop() }
    await startPrepared()
    h.repo.passenger.value = PassengerStatus(linkOpened: true, sharing: .sharing)
    await h.runCurrent()
    XCTAssertEqual(["서연 님이 픽업 위치를 확인했어요"], spoken)
  }
}

final class CarScreensTests: XCTestCase {
  func testPassengerLine_coversLinkSharingWalkingAndLate() {
    var s = Fixtures.state()
    XCTAssertEqual("아직 링크를 열지 않았어요", CarScreens.passengerLine(s))
    s.passenger = PassengerStatus(linkOpened: true)
    XCTAssertEqual("링크를 열었어요", CarScreens.passengerLine(s))
    s.passenger = PassengerStatus(linkOpened: true, sharing: .declined)
    XCTAssertEqual("링크를 열었어요 · 위치 공유 안 함", CarScreens.passengerLine(s))
    s.passenger = PassengerStatus(linkOpened: true, sharing: .sharing, location: Geo.offset(Fixtures.pickupLocation, east: 0, north: 126))
    XCTAssertEqual("위치 공유 중 · 약 130m", CarScreens.passengerLine(s))
    s.passenger.walk = WalkRoute(path: [], meters: 130, seconds: 100)
    XCTAssertEqual("걸어오는 중 · 도보 2분", CarScreens.passengerLine(s))
    s.passenger.location = Geo.offset(Fixtures.pickupLocation, east: 0, north: 5)
    s.passenger.late = true
    XCTAssertEqual("픽업 위치에 도착했어요 · 조금 늦는대요", CarScreens.passengerLine(s))
  }

  func testInfoScreens_neverExceedThreeButtons() {
    var s = Fixtures.state()
    for phase in [PickupPhase.driving, .waiting, .boarded] {
      s.phase = phase
      s.callOffered = true
      s.arrivedAtMillis = 0
      s.plan.destination = Fixtures.destination
      XCTAssertLessThanOrEqual(CarScreens.pickup(s, now: 0).buttons.count, CarInfoContent.maxButtons)
    }
  }

  func testBoardedWithoutDestination_saysMapsOpensNext() {
    var s = Fixtures.state()
    s.phase = .boarded
    s.boardedAtMillis = 10_000
    s.arrivedAtMillis = 2_000
    let content = CarScreens.pickup(s, now: 10_000)
    XCTAssertEqual(["끝내기"], content.buttonTitles)
    XCTAssertEqual("정차 후 8초 만에 탑승했어요", content.detail("탑승"))
    XCTAssertEqual("5초 뒤 지도 앱을 열어요", content.detail("다음"))
  }

  func testRefreshGate_rules() {
    var gate = CarRefreshGate()
    var s = Fixtures.state()
    XCTAssertEqual(.now, gate.decide(.init(s), nowMillis: 0))
    gate.didShow(.init(s), atMillis: 0)
    XCTAssertEqual(.skip, gate.decide(.init(s), nowMillis: 60_000, force: true))
    s.arrivalAtMillis += 60_000
    XCTAssertEqual(.later(atMillis: 10_000), gate.decide(.init(s), nowMillis: 3_000))
    XCTAssertEqual(.now, gate.decide(.init(s), nowMillis: 3_000, force: true))
    XCTAssertEqual(.now, gate.decide(.init(s), nowMillis: 10_000))
    s.phase = .waiting
    XCTAssertEqual(.now, gate.decide(.init(s), nowMillis: 1))
  }

  func testCandidateFromHistory_keepsWhoAndWhere() {
    let record = PickupRecords.of(Fixtures.state(), PickupOutcome(boarded: true, boardedAtMillis: 1, waitedSeconds: nil, pickupLocationChanges: 0, boardingSource: .manual), endedAtMillis: 2)
    let candidate = PickupCandidate(record: record)
    XCTAssertEqual(Fixtures.seoyeon, candidate.passenger)
    XCTAssertEqual(Fixtures.pickupLocation, candidate.pickupPoint)
    XCTAssertNil(candidate.destination)
  }

  func testCallURL_usesDigitsOnly() {
    XCTAssertEqual("tel:01000001234", CarScreens.callURL(Contact(id: "1", name: "이서연", phone: "010-0000-1234"))?.absoluteString)
  }
}
