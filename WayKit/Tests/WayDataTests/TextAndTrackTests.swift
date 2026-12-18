import Foundation
import XCTest
import WayData
import WayDomain

func seoulMillis(_ text: String) -> Int64 {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = .seoul
  formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
  return Int64(formatter.date(from: text)!.timeIntervalSince1970 * 1000)
}

final class PickupTextsTests: XCTestCase {
  private let link = "http://localhost:8080/p/abc"

  func testDeparture_followsWireframe() {
    XCTAssertEqual(
      "[WAY] 김도윤 님이 데리러 가고 있어요.\n"
        + "차량: 흰색 아반떼 12가 3456\n"
        + "픽업 위치: 신촌 XX 빌라 골목 입구 앞\n"
        + "도착 예정: 09:50\n"
        + "실시간 위치 보기 \(link)",
      PickupTexts.departure(
        driverName: "김도윤",
        vehicleDescription: "흰색 아반떼",
        plateNumber: "12가 3456",
        pickupTitle: "신촌 XX 빌라 골목 입구 앞",
        arrivalAt: "09:50",
        link: link
      )
    )
  }

  func testEtaChanged_followsWireframe() {
    XCTAssertEqual("[WAY] 도착 시간이 09:50 → 09:55로 바뀌었어요.\n\(link)", PickupTexts.etaChanged(before: "09:50", after: "09:55", link: link))
  }

  func testArrivingSoon_followsWireframe() {
    XCTAssertEqual("[WAY] 곧 도착해요! 약 5분 뒤 픽업 위치에 도착해요. 지금 나와서 기다려 주세요.\n\(link)", PickupTexts.arrivingSoon(link: link))
  }

  func testOf_turnsCarTextsIntoSameWording() {
    let vehicle = MyVehicle(description: "흰색 아반떼", plateNumber: "12가 3456", driverName: "김도윤")
    XCTAssertEqual(
      PickupTexts.departure(driverName: "김도윤", vehicleDescription: "흰색 아반떼", plateNumber: "12가 3456", pickupTitle: "신촌 XX 빌라 골목 입구 앞", arrivalAt: "09:50", link: link),
      PickupTexts.of(.departure(link: link, driverName: "김도윤", vehicle: vehicle, pickupTitle: "신촌 XX 빌라 골목 입구 앞", arrivalAtMillis: seoulMillis("2026-11-09T09:50:00")))
    )
    XCTAssertEqual(
      PickupTexts.etaChanged(before: "09:50", after: "09:55", link: link),
      PickupTexts.of(.etaChanged(link: link, beforeMillis: seoulMillis("2026-11-09T09:50:00"), afterMillis: seoulMillis("2026-11-09T09:55:00")))
    )
    XCTAssertEqual(PickupTexts.arrivingSoon(link: link), PickupTexts.of(.arrivingSoon(link: link)))
  }

  func testTimes_areSeoulTimeWhateverTheDeviceZone() {
    let at = seoulMillis("2026-11-09T07:05:09")
    XCTAssertEqual("07:05", TimeText.hhmm(at))
    XCTAssertEqual("07:05:09", TimeText.hhmmss(at))
    XCTAssertEqual("22:05", TimeText.hhmm(at, timeZone: TimeZone(identifier: "UTC")!))
  }
}

final class PickupTrackTests: XCTestCase {
  private let pickup = LatLng(37.5, 127.0)
  private let far = LatLng(37.51, 127.0)
  private let half = LatLng(37.505, 127.0)
  private let near = LatLng(37.5002, 127.0)

  private func parts(_ event: NavEvent?) -> (location: LatLng?, seconds: Int, meters: Int, arrival: Int64)? {
    guard case .progress(let location, let seconds, let meters, let arrival) = event else { return nil }
    return (location, seconds, meters, arrival)
  }

  func testProgress_usesTheNaviTrip_andShrinksItAsTheCarGetsCloser() throws {
    let trip = PickupTrack.Trip(meters: 1_500, seconds: 300, from: far)
    let atStart = try XCTUnwrap(parts(PickupTrack.progress(far, destination: pickup, trip: trip, now: 1_000)))
    XCTAssertEqual(1_500, atStart.meters)
    XCTAssertEqual(300, atStart.seconds)
    XCTAssertEqual(1_000 + 300_000, atStart.arrival)
    XCTAssertEqual(far, atStart.location)
    let halfway = try XCTUnwrap(parts(PickupTrack.progress(half, destination: pickup, trip: trip, now: 2_000)))
    XCTAssertEqual(750, halfway.meters, accuracy: 2)
    XCTAssertEqual(150, halfway.seconds, accuracy: 1)
  }

  func testProgress_withoutNaviAnswer_estimatesFromStraightDistance() throws {
    let p = try XCTUnwrap(parts(PickupTrack.progress(far, destination: pickup, trip: nil, now: 0)))
    XCTAssertEqual(1_447, p.meters, accuracy: 3)
    XCTAssertEqual(207, p.seconds, accuracy: 1)
  }

  func testProgress_knowingNothing_isNotReported() {
    XCTAssertNil(PickupTrack.progress(nil, destination: pickup, trip: nil, now: 0))
  }

  func testArrived_onlyWithinThirtyFiveMeters() {
    XCTAssertTrue(PickupTrack.arrived(near, destination: pickup))
    XCTAssertFalse(PickupTrack.arrived(half, destination: pickup))
    XCTAssertFalse(PickupTrack.arrived(nil, destination: pickup))
  }
}

final class MappersTests: XCTestCase {
  func testPassengerWalk_reachesTheDriverScreen() throws {
    let dto = PassengerStatusResponse(
      linkOpened: true,
      sharing: SharingWire.sharing,
      location: LatLngDto(lat: 37.5577, lng: 126.942),
      walk: WalkRouteResponse(path: [LatLngDto(lat: 37.5577, lng: 126.942), LatLngDto(lat: 37.5567, lng: 126.942)], meters: 120, seconds: 107)
    )
    let walk = try XCTUnwrap(dto.domain.walk)
    XCTAssertEqual([LatLng(37.5577, 126.942), LatLng(37.5567, 126.942)], walk.path)
    XCTAssertEqual(120, walk.meters)
    XCTAssertEqual(107, walk.seconds)
  }

  func testNoWalkYet_staysNull() {
    XCTAssertNil(PassengerStatusResponse(sharing: SharingWire.sharing).domain.walk)
  }

  func testPassengerFrame_missingKeysAndUnknownSharing_useDefaults() throws {
    let status = try JSONDecoder().decode(PassengerStatusResponse.self, from: Data(#"{"sharing":"SOMETHING","extra":1}"#.utf8)).domain
    XCTAssertEqual(PassengerStatus(), status)
  }

  func testStopZone_scheduleOnlyWhenComplete_andUnknownDaysDropped() throws {
    let json = #"""
    [{"id":"a","name":"정류장","rule":"상시","path":[{"lat":37.5,"lng":127.0}]},
     {"id":"b","name":"길가","rule":"평일","path":[],"radiusMeters":6.0,"days":["MONDAY","HOLIDAY","FRIDAY"],"startMinute":420,"endMinute":1320},
     {"id":"c","name":"반쪽","rule":"?","path":[],"days":["MONDAY"],"startMinute":420,"endMinute":null}]
    """#
    let zones = try JSONDecoder().decode([StopZoneResponse].self, from: Data(json.utf8)).map(\.domain)
    XCTAssertEqual(10.0, zones[0].radiusMeters)
    XCTAssertNil(zones[0].schedule)
    XCTAssertEqual(ZoneSchedule(days: [.monday, .friday], startMinute: 420, endMinute: 1320), zones[1].schedule)
    XCTAssertEqual(6.0, zones[1].radiusMeters)
    XCTAssertNil(zones[2].schedule)
  }

  func testCreateRequest_sendsCallNamesAndNoPhoneNumber() throws {
    let plan = PickupPlan(
      passenger: Contact(id: "c1", name: "이서연", phone: "01000001234"),
      place: nil,
      pickupPoint: PickupPoint(location: LatLng(37.5, 127.0), description: LocationDescription(title: "앞", detail: "길"), distanceFromPlaceMeters: nil),
      restriction: .notFound,
      route: RoutePreview(distanceMeters: 1, durationSeconds: 1),
      vehicle: FixedVehicleProfile.demo
    )
    let request = plan.createPickupRequest(arrivalAtMillis: 5)
    XCTAssertEqual("서연", request.passengerCallName)
    XCTAssertEqual("도윤", request.driverCallName)
    let json = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    XCTAssertFalse(json.contains("01000001234"))
    XCTAssertFalse(json.contains("placeName"))
  }

  func testOutcome_cancelledPickupIsSentAsNotBoarded() throws {
    let request = PickupOutcome(boarded: false, boardedAtMillis: nil, waitedSeconds: 12, pickupLocationChanges: 0, boardingSource: nil).request
    let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as! [String: Any]
    XCTAssertEqual(false, json["boarded"] as? Bool)
    XCTAssertEqual(12, json["waitedSeconds"] as? Int)
    XCTAssertEqual(0, json["pickupLocationChanges"] as? Int)
    XCTAssertNil(json["boardingSource"])
    XCTAssertEqual("MANUAL", PickupOutcome(boarded: true, boardedAtMillis: 1, waitedSeconds: nil, pickupLocationChanges: 0, boardingSource: .manual).request.boardingSource)
  }
}
