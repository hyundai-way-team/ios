import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport

@MainActor
final class DemoWayApiTests: XCTestCase {
  private let clock = ManualClock()

  private let request = CreatePickupRequest(
    passengerName: "이서연",
    passengerCallName: "서연",
    placeName: "신촌 XX 빌라",
    pickupPoint: FakeWorld.villaAlleyEntrance.dto,
    pickupTitle: "신촌 XX 빌라 골목 입구 앞",
    pickupDetail: "신촌로 · 도로 북쪽(빌라 쪽) 인도",
    arrivalAtEpochMillis: seoulMillis("2026-11-09T09:50:00"),
    vehicleDescription: "흰색 아반떼",
    plateNumber: "12가 3456",
    driverName: "김도윤",
    driverCallName: "도윤"
  )

  private func api(_ scenario: FakePassengerScenario = FakePassengerScenario()) -> DemoWayApi { DemoWayApi(clock: clock, scenario: scenario) }

  func testSearch_findsByNameAndByAddress() async {
    let api = api()
    let byName = await api.searchPlaces(query: "신촌xx")
    let byAddress = await api.searchPlaces(query: "신촌로 25길")
    let blank = await api.searchPlaces(query: "   ")
    XCTAssertEqual("신촌 XX 빌라", byName.value?.first?.name)
    XCTAssertEqual(["신촌 XX 빌라"], byAddress.value?.map(\.name))
    XCTAssertEqual(true, blank.value?.isEmpty)
  }

  func testZones_carryRadiusAndSchedule_forTheAppToJudge() async throws {
    let zones = try await api().stopZones(lat: FakeWorld.busStop.latitude, lng: FakeWorld.busStop.longitude, radiusMeters: 300).get()
    let byId = Dictionary(uniqueKeysWithValues: zones.map { ($0.id, $0) })
    let busStop = try XCTUnwrap(byId["bus-stop"])
    XCTAssertEqual(12.0, busStop.radiusMeters)
    XCTAssertNil(busStop.days)
    let curb = try XCTUnwrap(byId["south-curb"])
    XCTAssertEqual(["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY"], curb.days)
    XCTAssertEqual(7 * 60, curb.startMinute)
    XCTAssertEqual(22 * 60, curb.endMinute)
  }

  func testDescribe_namesAlleyEntranceAndRoadSide() async throws {
    let d = try await api().describeLocation(lat: FakeWorld.villaAlleyEntrance.latitude, lng: FakeWorld.villaAlleyEntrance.longitude).get()
    XCTAssertEqual("신촌 XX 빌라 골목 입구 앞", d.title)
    XCTAssertEqual("신촌로 · 도로 북쪽(빌라 쪽) 인도", d.detail)
  }

  func testCreate_textsLinkThenPassengerOpensAndWalksAfterArrivingSoon() async throws {
    let api = api()
    let created = try await api.createPickup(request).get()
    XCTAssertEqual(1, api.messages.count)
    XCTAssertTrue(api.messages[0].text.contains("12가 3456"))
    XCTAssertTrue(api.messages[0].text.contains("09:50"))
    XCTAssertTrue(created.shareUrl.hasPrefix("https://way.mock/p/"))

    await clock.advance(by: 4_100)
    await clock.runCurrent()
    var now = try XCTUnwrap(api.status(of: created.pickupId))
    XCTAssertTrue(now.linkOpened)
    XCTAssertEqual(SharingWire.sharing, now.sharing)
    let home = try XCTUnwrap(now.location?.domain)
    XCTAssertEqual(130.0, Geo.distanceMeters(home, FakeWorld.villaAlleyEntrance), accuracy: 1.0)

    await clock.advance(by: 30_000)
    XCTAssertEqual(home, api.status(of: created.pickupId)?.location?.domain)

    _ = await api.sendNotification(pickupId: created.pickupId, NotificationRequest(type: NotificationType.arrivingSoon, arrivalAtEpochMillis: request.arrivalAtEpochMillis))
    XCTAssertTrue(api.messages.last?.text.hasPrefix("[WAY] 곧 도착해요") == true)
    await clock.advance(by: 10_100)
    now = try XCTUnwrap(api.status(of: created.pickupId))
    XCTAssertEqual(130.0 - 13.0, Geo.distanceMeters(try XCTUnwrap(now.location?.domain), FakeWorld.villaAlleyEntrance), accuracy: 1.5)
  }

  func testEtaChanged_textsBeforeAndAfter() async throws {
    let api = api()
    let id = try await api.createPickup(request).get().pickupId
    _ = await api.sendNotification(
      pickupId: id,
      NotificationRequest(type: NotificationType.etaChanged, arrivalAtEpochMillis: seoulMillis("2026-11-09T09:55:00"), previousArrivalAtEpochMillis: request.arrivalAtEpochMillis)
    )
    XCTAssertTrue(api.messages.last?.text.hasPrefix("[WAY] 도착 시간이 09:50 → 09:55로 바뀌었어요.") == true)
  }

  func testDeclined_hidesLocation() async throws {
    var scenario = FakePassengerScenario()
    scenario.sharesLocation = false
    let api = api(scenario)
    let id = try await api.createPickup(request).get().pickupId
    await clock.advance(by: 5_000)
    let now = try XCTUnwrap(api.status(of: id))
    XCTAssertEqual(SharingWire.declined, now.sharing)
    XCTAssertNil(now.location)
  }

  func testComplete_endsSharing() async throws {
    let api = api()
    let id = try await api.createPickup(request).get().pickupId
    var last: PassengerStatusResponse?
    let subscription = api.passengerUpdates(pickupId: id).observe { last = $0 }
    defer { subscription.cancel() }
    _ = await api.reportArrival(pickupId: id, ArrivalRequest(arrivedAtEpochMillis: clock.now(), waitSeconds: 60))
    _ = await api.completePickup(pickupId: id, CompletePickupRequest(boarded: true, waitedSeconds: 38, pickupLocationChanges: 0, boardingSource: "DOOR"))
    XCTAssertEqual(SharingWire.ended, last?.sharing)
    XCTAssertNil(last?.location)
    XCTAssertTrue(api.messages.allSatisfy { $0.to == "이서연" })
  }

  func testShareLink_looksLikeTheKotlinDemo() async throws {
    let url = try await api().createPickup(request).get().shareUrl
    XCTAssertEqual("https://way.mock/p/1mtgu1s", url)
  }

  func testRestriction_demoNeighborhood_judgedByAppRules() async throws {
    let repo = WayStopRestrictionRepository(api: api())
    func judge(_ at: LatLng, _ time: String) async throws -> StopRestriction {
      StopRestrictionRules.check(at, arrivalAtMillis: seoulMillis(time), zones: try await repo.zonesNear(at, radiusMeters: 100).get())
    }
    let bus = try await judge(FakeWorld.busStop, "2026-11-14T23:30:00")
    guard case .noStopping(let zone) = bus else { return XCTFail("정류장은 정차 금지여야 해요") }
    XCTAssertEqual("절대 주정차 금지 · 상시", zone.rule)
    let villa = try await judge(FakeWorld.villaAlleyEntrance, "2026-11-09T09:50:00")
    XCTAssertEqual(.notFound, villa)
    let curb = Geo.offset(LatLng(try XCTUnwrap(FakeWorld.latitudeAt(FakeWorld.sinchonRoSouth, longitude: 126.944)), 126.944), east: 0, north: -8)
    guard case .noStopping = try await judge(curb, "2026-11-09T09:50:00") else { return XCTFail("평일 아침 남쪽 길가는 정차 금지여야 해요") }
    let night = try await judge(curb, "2026-11-09T22:30:00")
    let saturday = try await judge(curb, "2026-11-14T09:50:00")
    XCTAssertEqual(.notFound, night)
    XCTAssertEqual(.notFound, saturday)
  }
}

@MainActor
final class SimulatedNavigatorTests: XCTestCase {
  func testDrive_progressesWithTrafficDelayThenArrives() async throws {
    let clock = ManualClock()
    let nav = SimulatedNavigator(clock: clock)
    let preview = try await nav.preview(destination: FakeWorld.villaAlleyEntrance, name: "픽업")
    var events: [NavEvent] = []
    let subscription = nav.events.subscribe { events.append($0) }
    defer { subscription.cancel() }
    try await nav.startGuidance(destination: FakeWorld.villaAlleyEntrance, name: "픽업", address: "")
    await clock.advance(by: 120_000)

    let progress: [(meters: Int, arrival: Int64)] = events.compactMap {
      if case .progress(_, _, let meters, let arrival) = $0 { (meters, arrival) } else { nil }
    }
    guard case .arrived(let arrivedAt) = events.last else { return XCTFail("도착해야 해요") }
    XCTAssertEqual(0, progress.last?.meters)
    let firstEta = try XCTUnwrap(progress.first?.arrival)
    XCTAssertLessThanOrEqual(abs(firstEta - Int64(preview.durationSeconds) * 1000), 1_000)
    let lastEta = try XCTUnwrap(progress.last?.arrival)
    XCTAssertLessThanOrEqual(abs(lastEta - firstEta - 4 * 60_000), 1_000)
    XCTAssertLessThan(arrivedAt / 1000, Int64((preview.durationSeconds + 240) / 20 + 2))
  }

  func testRoute_followsSinchonRoFromCarStart() async throws {
    let nav = SimulatedNavigator(clock: ManualClock())
    let route = try await nav.preview(destination: FakeWorld.villaAlleyEntrance, name: "픽업")
    XCTAssertGreaterThan(route.path.count, 5)
    XCTAssertEqual(FakeWorld.carStart, route.path.first)
    XCTAssertEqual(FakeWorld.villaAlleyEntrance, route.path.last)
    for point in route.path.dropFirst().dropLast() {
      XCTAssertTrue(FakeWorld.sinchonRoNorth.contains(point))
    }
    XCTAssertTrue((1_600...2_000).contains(route.distanceMeters), "\(route.distanceMeters)m")
    XCTAssertGreaterThan(route.durationSeconds, 6 * 60)
  }
}

@MainActor
final class PickupHistoryFileTests: XCTestCase {
  private var dir: URL!
  private var file: URL { dir.appendingPathComponent("pickup_history.json") }
  private let now: Int64 = 1_800_000_000_000

  override func setUp() async throws {
    dir = FileManager.default.temporaryDirectory.appendingPathComponent("way-history-\(UUID().uuidString)")
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: dir)
  }

  private func demo() -> [PickupRecord] { FakeWorld.demoHistory(now: now) }

  func testFirstRun_showsSeed_thenSavedRecordsSurviveRestart() async throws {
    let first = FilePickupHistoryRepository(file: file, seed: { self.demo() })
    let seeded = await first.recent(limit: 5)
    XCTAssertEqual(["demo-1", "demo-2"], seeded.map(\.id))
    var again = demo()[0]
    again.id = "pk_new"
    again.endedAtMillis = now
    try await first.save(again)

    let restarted = FilePickupHistoryRepository(file: file, seed: { XCTFail("파일이 있으면 seed 를 쓰지 않는다"); return [] })
    let recent = await restarted.recent(limit: 5)
    XCTAssertEqual(["pk_new", "demo-2"], recent.map(\.id))
    XCTAssertEqual(again, recent.first)
  }

  func testBrokenFile_startsEmpty() async throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("{ 깨진 파일".utf8).write(to: file)
    let history = FilePickupHistoryRepository(file: file, seed: { self.demo() })
    let recent = await history.recent(limit: 5)
    XCTAssertTrue(recent.isEmpty)
    var record = demo()[1]
    record.passenger = Contact(id: "c-jiho", name: "박지호", phone: "01000009012")
    try await history.save(record)
    let saved = await history.recent(limit: 5)
    XCTAssertEqual([record], saved)
  }

  func testFile_usesKotlinKeys_andLeavesOutEmptyOptionals() async throws {
    let history = FilePickupHistoryRepository(file: file)
    var record = demo()[0]
    record.place = nil
    record.waitedSeconds = nil
    record.pickupPoint.distanceFromPlaceMeters = nil
    try await history.save(record)
    let stored = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]]).first
    XCTAssertEqual(
      ["boarded", "endedAtEpochMillis", "id", "passengerId", "passengerName", "passengerPhone", "pickupDetail", "pickupLocationChanges", "pickupPoint", "pickupTitle"],
      stored?.keys.sorted()
    )
    XCTAssertEqual(["lat", "lng"], (stored?["pickupPoint"] as? [String: Any])?.keys.sorted())
  }

  func testKotlinWrittenFile_isRead() async throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let kotlin = #"""
    [{"id":"pk_1","passengerId":"c-1","passengerName":"이서연","passengerPhone":"01000001234",
      "place":{"id":"poi:12","name":"빌라","address":"서울","location":{"lat":37.5,"lng":126.9}},
      "pickupPoint":{"lat":37.51,"lng":126.91},"pickupTitle":"골목 앞","pickupDetail":"인도",
      "distanceFromPlaceMeters":40,"boarded":true,"pickupLocationChanges":0,"waitedSeconds":38,
      "endedAtEpochMillis":1734500000000,"futureKey":true}]
    """#
    try Data(kotlin.utf8).write(to: file)
    let read = await FilePickupHistoryRepository(file: file).recent(limit: 1)
    let record = try XCTUnwrap(read.first)
    XCTAssertEqual("이서연", record.passenger.name)
    XCTAssertEqual(LatLng(37.5, 126.9), record.place?.location)
    XCTAssertEqual(40, record.pickupPoint.distanceFromPlaceMeters)
    XCTAssertEqual(38, record.waitedSeconds)
    XCTAssertEqual(1_734_500_000_000, record.endedAtMillis)
  }

  private let station = Place(id: "tmap:1102539", name: "신촌역[2호선]", address: "서울 마포구 노고산동", location: LatLng(37.5552756, 126.9367251))

  func testTmapPlaces_areDroppedFromTheFile_aDayAfterThePickupEnded() async throws {
    XCTAssertEqual(86_400_000, TmapRetention.keepMillis)
    let clock = ManualClock(startMillis: now)
    let history = FilePickupHistoryRepository(file: file, clock: clock)
    var record = demo()[0]
    record.id = "pk_tmap"
    record.place = station
    record.endedAtMillis = now
    try await history.save(record)

    await clock.advance(by: TmapRetention.keepMillis - 1)
    let fresh = await history.recent(limit: 5)
    XCTAssertEqual([record], fresh)
    XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("tmap:1102539"))

    await clock.advance(by: 1)
    let afterADay = await history.recent(limit: 5)
    let kept = try XCTUnwrap(afterADay.first)
    XCTAssertNil(kept.place)
    XCTAssertNil(kept.pickupPoint.distanceFromPlaceMeters, "TMAP 장소와의 거리도 같이 빼요")
    XCTAssertEqual(record.pickupPoint.location, kept.pickupPoint.location, "운전자가 고른 핀은 남아요")
    XCTAssertEqual(record.pickupPoint.description, kept.pickupPoint.description)
    XCTAssertEqual(record.passenger, kept.passenger)
    let text = try String(contentsOf: file, encoding: .utf8)
    XCTAssertFalse(text.contains("tmap:"))
    XCTAssertFalse(text.contains("신촌역[2호선]"))
  }

  func testPlacesNotFromTmap_doNotExpire() async throws {
    let history = FilePickupHistoryRepository(file: file, clock: ManualClock(startMillis: now + 30 * TmapRetention.keepMillis))
    var record = demo()[0]
    record.endedAtMillis = now
    try await history.save(record)
    let kept = await history.recent(limit: 5)
    XCTAssertEqual([record], kept)
  }

  func testAFileWrittenBeforeTheRule_dropsOldTmapPlaces_andKeepsTheRest() async throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let old = #"""
    [{"id":"pk_1","passengerId":"c-1","passengerName":"이서연","passengerPhone":"01000001234",
      "place":{"id":"tmap:1102539","name":"신촌역[2호선]","address":"서울 마포구 노고산동","location":{"lat":37.5552756,"lng":126.9367251}},
      "pickupPoint":{"lat":37.5554,"lng":126.937},"pickupTitle":"신촌역 2번 출구 앞","pickupDetail":"신촌로 · 노고산동",
      "distanceFromPlaceMeters":25,"boarded":true,"pickupLocationChanges":1,"waitedSeconds":38,
      "endedAtEpochMillis":1734500000000},
     {"id":"pk_2","passengerId":"c-2","passengerName":"김민준","passengerPhone":"01000005678",
      "place":{"id":"villa","name":"신촌 XX 빌라","address":"서울","location":{"lat":37.5571,"lng":126.942}},
      "pickupPoint":{"lat":37.5567,"lng":126.942},"pickupTitle":"골목 앞","pickupDetail":"인도",
      "distanceFromPlaceMeters":40,"boarded":true,"pickupLocationChanges":0,"waitedSeconds":20,
      "endedAtEpochMillis":1734400000000}]
    """#
    try Data(old.utf8).write(to: file)

    let read = await FilePickupHistoryRepository(file: file, clock: ManualClock(startMillis: now)).recent(limit: 5)
    XCTAssertEqual(["pk_1", "pk_2"], read.map(\.id))
    XCTAssertNil(read[0].place)
    XCTAssertEqual(LatLng(37.5554, 126.937), read[0].pickupPoint.location)
    XCTAssertEqual(LocationDescription(title: "신촌역 2번 출구 앞", detail: "신촌로 · 노고산동"), read[0].pickupPoint.description)
    XCTAssertEqual(1, read[0].pickupLocationChanges)
    XCTAssertEqual("villa", read[1].place?.id)
    XCTAssertEqual(40, read[1].pickupPoint.distanceFromPlaceMeters)
    XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("tmap:"))
  }

  func testSave_keepsTheDurableWording_notTheNameOnScreen() async throws {
    let apple = LocationDescription(title: "신촌역 앞", detail: "신촌로 · 노고산동 · 서울특별시")
    var asked: [PickupPoint] = []
    let history = FilePickupHistoryRepository(file: file, clock: ManualClock(startMillis: now), durableDescription: { point in
      asked.append(point)
      return apple
    })
    var record = demo()[0]
    record.pickupPoint.description = LocationDescription(title: "신촌빌딩 앞", detail: "서울특별시 마포구 신촌로 90")
    try await history.save(record)

    XCTAssertEqual([record.pickupPoint], asked)
    let recent = await history.recent(limit: 1)
    let saved = try XCTUnwrap(recent.first)
    XCTAssertEqual(apple, saved.pickupPoint.description)
    XCTAssertEqual(record.pickupPoint.location, saved.pickupPoint.location)
    XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("신촌빌딩"))
  }
}
