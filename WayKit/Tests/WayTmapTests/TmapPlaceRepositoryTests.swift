import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport
import WayTmap

@MainActor
final class TmapPlaceRepositoryTests: XCTestCase {
  private let here = LatLng(37.5561, 126.9371)
  private let pin = LatLng(37.5567, 126.942)

  private func repository(_ transport: RecordingTransport, location: FakeLocation? = nil, fallback: RecordingPlaces = RecordingPlaces()) -> TmapPlaceRepository {
    let client = TmapClient(appKey: "test-key", transport: transport, clock: ManualClock(startMillis: seoulMillis("2026-12-20T10:00:00")), log: { _ in })
    return TmapPlaceRepository(client: client, location: location ?? FakeLocation(here), fallback: fallback)
  }

  func testSearch_asksTmapForEightPlacesAroundHere() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("pois-sinchon")])
    let fallback = RecordingPlaces()
    let places = await repository(transport, fallback: fallback).search("신촌")

    XCTAssertEqual(
      [
        Place(id: "tmap:1135931", name: "신촌역[2호선]", address: "서울특별시 마포구 신촌로 90", location: LatLng(37.55519, 126.93694)),
        Place(id: "tmap:5843211", name: "신촌역[경의중앙선]", address: "서울 서대문구 대현동 36-1", location: LatLng(37.55985, 126.9426)),
        Place(id: "tmap:187420", name: "현대백화점 신촌점", address: "서울특별시 서대문구 신촌로 83", location: LatLng(37.556, 126.9359)),
      ],
      places,
      "같은 동의 장소도 가를 수 있게 도로명 주소, 없으면 번지까지 적은 지번 주소를 보여 줘요"
    )
    XCTAssertTrue(places.allSatisfy(TmapPlaceRepository.isTmap))
    let query = try XCTUnwrap(transport.requests.first).queryItems
    XCTAssertEqual("8", query["count"])
    XCTAssertEqual("R", query["searchtypCd"])
    XCTAssertEqual("20", query["radius"])
    XCTAssertEqual("37.5561000", query["centerLat"])
    XCTAssertEqual("126.9371000", query["centerLon"])
    XCTAssertEqual([], fallback.searched)
  }

  func testSearch_needsTwoCharacters() async {
    let transport = RecordingTransport()
    let fallback = RecordingPlaces()
    let places = repository(transport, fallback: fallback)
    let none = await places.search("")
    let one = await places.search(" 신 ")
    XCTAssertEqual([], none)
    XCTAssertEqual([], one)
    XCTAssertEqual(0, transport.calls)
    XCTAssertEqual([], fallback.searched, "한 글자는 TMAP 도 Apple 지도도 묻지 않아요")
    XCTAssertEqual(2, TmapPlaceRepository.minQueryLength)
    XCTAssertEqual(8, TmapPlaceRepository.resultCount)
  }

  func testSearch_withoutALocation_searchesNationwide() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("pois-sinchon")])
    _ = await repository(transport, location: FakeLocation(nil)).search("신촌")
    XCTAssertNil(transport.requests.first?.queryItems["centerLat"])
    XCTAssertEqual("A", transport.requests.first?.queryItems["searchtypCd"])
  }

  func testSearch_fallsBackWhenTmapHasNothingOrFails() async throws {
    for reply in [RecordingTransport.Reply.status(204, Data()), .status(500, Data()), .failure(.notConnectedToInternet), try RecordingTransport.fixture("error-429-quota-exceeded", status: 429)] {
      let fallback = RecordingPlaces()
      let places = await repository(RecordingTransport([reply]), fallback: fallback).search(" 연남동 ")
      XCTAssertEqual(fallback.results, places, "\(reply)")
      XCTAssertEqual([" 연남동 "], fallback.searched, "\(reply)")
    }
  }

  func testACancelledSearch_doesNotAskTheFallback() async throws {
    let transport = RecordingTransport([.hang])
    let fallback = RecordingPlaces()
    let places = repository(transport, fallback: fallback)
    let task = Task { await places.search("신촌") }
    try await waitUntil("TMAP 물음") { transport.calls == 1 }
    task.cancel()
    let found = await task.value
    XCTAssertEqual([], found)
    XCTAssertEqual([], fallback.searched, "글자를 더 치면 앞 검색은 버려지니 Apple 지도에 묻지 않아요")
  }

  func testDescribe_usesTheBuildingName_andTheRoadAddress() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("reverse-sinchon")])
    let fallback = RecordingPlaces()
    let description = await repository(transport, fallback: fallback).describe(pin)
    XCTAssertEqual(LocationDescription(title: "신촌빌딩 앞", detail: "서울특별시 마포구 신촌로 90"), description)
    try await waitUntil("Apple 지도 이름") { fallback.described == [pin] }
  }

  func testDescribe_wording_whenTheresNoBuildingName() {
    XCTAssertEqual(
      LocationDescription(title: "신촌로 90 앞", detail: "서울특별시 마포구 신촌로 90"),
      TmapPlaceRepository.description(of: TmapAddress(cityDo: "서울특별시", guGun: "마포구", legalDong: "노고산동", bunji: "31-10", roadName: "신촌로", buildingIndex: "90"))
    )
    XCTAssertEqual(
      LocationDescription(title: "노고산동 31-10 앞", detail: "서울특별시 마포구 노고산동 31-10"),
      TmapPlaceRepository.description(of: TmapAddress(cityDo: "서울특별시", guGun: "마포구", legalDong: "노고산동", bunji: "31-10"))
    )
    XCTAssertEqual(
      LocationDescription(title: "연세로 앞", detail: "서울특별시 서대문구 연세로"),
      TmapPlaceRepository.description(of: TmapAddress(cityDo: "서울특별시", guGun: "서대문구", roadName: "연세로"))
    )
    XCTAssertNil(TmapPlaceRepository.description(of: TmapAddress(full: "서울특별시", cityDo: "서울특별시")))
  }

  func testDescribe_aRoadAddressFoundFarAway_isNotUsedForTheTitle() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("reverse-extended")])
    let fallback = RecordingPlaces()
    let description = await repository(transport, fallback: fallback).describe(pin)
    XCTAssertEqual(
      LocationDescription(title: "망원동 205-1 앞", detail: "서울특별시 마포구 망원동 205-1"),
      description,
      "412m 떨어진 건물 이름으로 부르면 동승자가 엉뚱한 곳에 가요"
    )
    try await waitUntil("Apple 지도 이름") { fallback.described == [pin] }
  }

  func testDescribe_wording_dependsOnHowFarTheRoadAddressIs() {
    func address(_ mappingDistance: Double?, lot: Bool = true) -> TmapAddress {
      TmapAddress(
        cityDo: "서울특별시", guGun: "마포구", legalDong: lot ? "노고산동" : "", bunji: lot ? "31-10" : "",
        roadName: "신촌로", buildingIndex: "90", buildingName: "신촌빌딩", mappingDistance: mappingDistance
      )
    }
    XCTAssertEqual(30, TmapPlaceRepository.nearbyAddressMeters)
    let near = LocationDescription(title: "신촌빌딩 앞", detail: "서울특별시 마포구 신촌로 90")
    let far = LocationDescription(title: "노고산동 31-10 앞", detail: "서울특별시 마포구 노고산동 31-10")
    XCTAssertEqual(near, TmapPlaceRepository.description(of: address(nil)))
    XCTAssertEqual(near, TmapPlaceRepository.description(of: address(12.5)))
    XCTAssertEqual(near, TmapPlaceRepository.description(of: address(30)))
    XCTAssertEqual(far, TmapPlaceRepository.description(of: address(30.1)))
    XCTAssertNil(TmapPlaceRepository.description(of: address(412, lot: false)), "번지도 없으면 Apple 지도에 물어요")
  }

  func testDescribe_fallsBackWhenTmapHasNoAddress() async throws {
    for reply in [RecordingTransport.Reply.status(204, Data()), RecordingTransport.json(#"{"addressInfo":{"city_do":"서울특별시","fullAddress":"서울특별시"}}"#), .failure(.timedOut)] {
      let fallback = RecordingPlaces()
      let description = await repository(RecordingTransport([reply]), fallback: fallback).describe(pin)
      XCTAssertEqual(fallback.description, description, "\(reply)")
      XCTAssertEqual([pin], fallback.described, "\(reply)")
    }
  }

  func testDescribedByTmap_onlyForTheWordingTmapGaveForThatSpot() async throws {
    let transport = RecordingTransport([
      try RecordingTransport.fixture("reverse-sinchon"),
      .status(500, Data()),
      try RecordingTransport.fixture("error-403-invalid-key", status: 403),
    ])
    let fallback = RecordingPlaces()
    let places = repository(transport, fallback: fallback)
    func point(_ location: LatLng, _ description: LocationDescription) -> PickupPoint {
      PickupPoint(location: location, description: description, distanceFromPlaceMeters: nil)
    }

    let fromTmap = await places.describe(pin)
    XCTAssertTrue(places.describedByTmap(point(pin, fromTmap)))
    XCTAssertFalse(places.describedByTmap(point(pin, fallback.description)))
    XCTAssertFalse(places.describedByTmap(point(LatLng(37.56, 126.95), fromTmap)))

    let elsewhere = LatLng(37.5601, 126.9501)
    let fromApple = await places.describe(elsewhere)
    XCTAssertEqual(fallback.description, fromApple)
    XCTAssertFalse(places.describedByTmap(point(elsewhere, fromApple)), "TMAP 이 답하지 못해 Apple 지도가 부른 이름이에요")

    _ = await places.describe(LatLng(37.5701, 126.9601))
    let afterBadKey = await places.describe(pin)
    XCTAssertEqual(fallback.description, afterBadKey)
    XCTAssertFalse(places.describedByTmap(point(pin, fromTmap)), "키가 막힌 뒤에는 같은 곳도 TMAP 이 부른 이름이 아니에요")
  }

  func testDescribedByTmap_remembersOnlyTheLastFewSpots() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("reverse-sinchon"))
    let places = repository(transport)
    let spots = (0..<(TmapPlaceRepository.rememberedDescriptions + 5)).map { LatLng(37.55 + Double($0) * 0.001, 126.94) }
    var described: [PickupPoint] = []
    for spot in spots {
      described.append(PickupPoint(location: spot, description: await places.describe(spot), distanceFromPlaceMeters: nil))
    }
    XCTAssertEqual(20, TmapPlaceRepository.rememberedDescriptions)
    XCTAssertFalse(places.describedByTmap(described[4]))
    XCTAssertTrue(places.describedByTmap(described[5]))
    XCTAssertTrue(places.describedByTmap(described[24]))
  }

  func testDurableDescription_isTheAppleMapsWording_forANameTmapGave() async throws {
    let transport = RecordingTransport([
      try RecordingTransport.fixture("reverse-sinchon"),
      .status(500, Data()),
      try RecordingTransport.fixture("error-403-invalid-key", status: 403),
    ])
    let fallback = RecordingPlaces()
    let places = repository(transport, fallback: fallback)
    func point(_ location: LatLng, _ description: LocationDescription) -> PickupPoint {
      PickupPoint(location: location, description: description, distanceFromPlaceMeters: 40)
    }

    let fromTmap = await places.describe(pin)
    try await waitUntil("Apple 지도 이름") { fallback.described == [pin] }
    XCTAssertNotEqual(fallback.description, fromTmap)
    XCTAssertEqual(fallback.description, places.durableDescription(of: point(pin, fromTmap)), "기록에는 TMAP 이 지은 이름 대신 Apple 지도 이름을 남겨요")

    let elsewhere = LatLng(37.5601, 126.9501)
    let fromApple = await places.describe(elsewhere)
    XCTAssertEqual(fromApple, places.durableDescription(of: point(elsewhere, fromApple)))
    let demo = LocationDescription(title: "신촌 XX 빌라 골목 입구 앞", detail: "신촌로 · 도로 북쪽(빌라 쪽) 인도")
    XCTAssertEqual(demo, places.durableDescription(of: point(here, demo)), "TMAP 이 지은 이름이 아니면 그대로 남겨요")

    _ = await places.describe(LatLng(37.5701, 126.9601))
    _ = await places.describe(pin)
    XCTAssertFalse(places.describedByTmap(point(pin, fromTmap)))
    XCTAssertEqual(fallback.description, places.durableDescription(of: point(pin, fromTmap)), "같은 곳을 다시 물어 TMAP 이 답하지 못해도 예전 TMAP 이름은 남기지 않아요")
  }

  func testDurableDescription_beforeAppleMapsAnswers_isTheAppsOwnWording() async throws {
    let slow = ManualClock()
    let apple = SlowPlaces(clock: slow)
    let client = TmapClient(appKey: "test-key", transport: RecordingTransport([try RecordingTransport.fixture("reverse-sinchon")]), clock: ManualClock(startMillis: seoulMillis("2026-12-20T10:00:00")), log: { _ in })
    let places = TmapPlaceRepository(client: client, location: FakeLocation(here), fallback: apple)

    let fromTmap = await places.describe(pin)
    let point = PickupPoint(location: pin, description: fromTmap, distanceFromPlaceMeters: nil)
    XCTAssertEqual(LocationDescription(title: "지도에서 고른 위치", detail: ""), TmapPlaceRepository.unnamedDescription)
    XCTAssertEqual(TmapPlaceRepository.unnamedDescription, places.durableDescription(of: point))

    try await waitUntil("Apple 지도 물음") { slow.pendingSleeps == 1 }
    await slow.advance(by: 1_001)
    try await waitUntil("Apple 지도 이름") { places.durableDescription(of: point) == apple.description }
  }

  func testHistory_keepsOnlyTheAppleMapsWording_ofAPinTmapNamed() async throws {
    let fallback = RecordingPlaces()
    let places = repository(RecordingTransport([try RecordingTransport.fixture("reverse-sinchon")]), fallback: fallback)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("way-tmap-history-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let history = FilePickupHistoryRepository(file: file, durableDescription: { places.durableDescription(of: $0) })

    let fromTmap = await places.describe(pin)
    try await waitUntil("Apple 지도 이름") { fallback.described == [pin] }
    let record = PickupRecord(
      id: "pk_1",
      passenger: Contact(id: "c1", name: "이서연", phone: "01000001234"),
      place: nil,
      pickupPoint: PickupPoint(location: pin, description: fromTmap, distanceFromPlaceMeters: nil),
      boarded: true,
      pickupLocationChanges: 0,
      waitedSeconds: 30,
      endedAtMillis: seoulMillis("2026-12-20T10:30:00")
    )
    try await history.save(record)

    let saved = await history.recent(limit: 1)
    XCTAssertEqual(fallback.description, saved.first?.pickupPoint.description)
    XCTAssertEqual(pin, saved.first?.pickupPoint.location)
    let text = try String(contentsOf: file, encoding: .utf8)
    XCTAssertFalse(text.contains(fromTmap.title))
    XCTAssertFalse(text.contains(fromTmap.detail))
  }

  func testABadKey_sendsEverythingToTheFallback_withoutAskingTmapAgain() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-403-invalid-key", status: 403)], otherwise: try RecordingTransport.fixture("pois-sinchon"))
    let fallback = RecordingPlaces()
    let places = repository(transport, fallback: fallback)
    _ = await places.search("신촌")
    _ = await places.search("연남동")
    _ = await places.describe(pin)
    XCTAssertEqual(1, transport.calls)
    XCTAssertEqual(["신촌", "연남동"], fallback.searched)
    XCTAssertEqual([pin], fallback.described)
  }
}

final class TmapServicesTests: XCTestCase {
  func testNoKey_meansNoClient() {
    XCTAssertNil(TmapServices.make(appKey: nil))
    XCTAssertNil(TmapServices.make(appKey: ""))
    XCTAssertNil(TmapServices.make(appKey: " \n"))
  }

  func testAKey_makesAClientForTheRealHost_unlessABaseUrlIsGiven() {
    XCTAssertEqual(URL(string: "https://apis.openapi.sk.com"), TmapServices.make(appKey: "test-key")?.baseURL)
    XCTAssertEqual(URL(string: "http://localhost:8790"), TmapServices.make(appKey: "test-key", baseURL: URL(string: "http://localhost:8790"))?.baseURL)
    XCTAssertEqual(TmapClient.defaultBaseURL, TmapServices.make(appKey: "test-key", baseURL: URL(string: "ftp://localhost"))?.baseURL)
    XCTAssertEqual(TmapClient.defaultBaseURL, TmapServices.make(appKey: "test-key", baseURL: URL(string: "localhost:8790"))?.baseURL)
  }

  func testAttribution_namesOnlyTheTmapDataOnScreen() {
    XCTAssertEqual("장소 TMAP", TmapAttribution.places)
    XCTAssertEqual("경로 TMAP", TmapAttribution.routes)
    XCTAssertEqual("경로·장소 TMAP", TmapAttribution.routesAndPlaces)
    XCTAssertEqual("경로·장소 TMAP", TmapAttribution.text(routes: true, places: true))
    XCTAssertEqual("경로 TMAP", TmapAttribution.text(routes: true, places: false))
    XCTAssertEqual("장소 TMAP", TmapAttribution.text(routes: false, places: true))
    XCTAssertNil(TmapAttribution.text(routes: false, places: false))
  }
}

@MainActor
private final class SlowPlaces: PlaceRepository {
  let clock: ManualClock
  let description = LocationDescription(title: "신촌역 앞", detail: "신촌로 · 노고산동 · 서울특별시")

  init(clock: ManualClock) {
    self.clock = clock
  }

  func search(_ query: String) async -> [Place] { [] }

  func describe(_ location: LatLng) async -> LocationDescription {
    try? await clock.sleep(milliseconds: 1_000)
    return description
  }
}
