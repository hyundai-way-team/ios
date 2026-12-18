import XCTest
import WayDomain

final class ContactTests: XCTestCase {
  func testCallName_dropsSurnameOfThreeLetterKoreanName() {
    XCTAssertEqual("서연", Contact(id: "1", name: "이서연", phone: "01000001234").callName)
    XCTAssertEqual("지수", Contact(id: "2", name: "지수", phone: "01000001234").callName)
    XCTAssertEqual("남궁민수", Contact(id: "3", name: "남궁민수", phone: "01000001234").callName)
    XCTAssertEqual("Alex", Contact(id: "4", name: "Alex", phone: "01000001234").callName)
    XCTAssertEqual("도윤", CallNames.of("김도윤"))
  }

  func testCallName_countsScalarsLikeKotlin() {
    let decomposed = "이서연".decomposedStringWithCanonicalMapping
    XCTAssertEqual(decomposed, CallNames.of(decomposed))
  }

  func testMaskedPhone_hidesMiddleDigits() {
    XCTAssertEqual("010-****-1234", Contact(id: "1", name: "이서연", phone: "01000001234").maskedPhone)
    XCTAssertEqual("010-****-5678", PhoneNumbers.mask("010-1234-5678"))
    XCTAssertEqual("****1234", PhoneNumbers.mask("1234"))
  }

  func testDisplayPhone_spacesDashesLikeWireframe() {
    XCTAssertEqual("010 - 0000 - 1234", Contact(id: "1", name: "이서연", phone: "01000001234").displayPhone)
    XCTAssertEqual("010 - 123 - 4567", PhoneNumbers.display("0101234567"))
    XCTAssertEqual("02 - 1234 - 5678", PhoneNumbers.display("02-1234-5678"))
    XCTAssertEqual("1234", PhoneNumbers.display("1234"))
  }

  func testDisplayMaskedPhone_hidesMiddleLikeConfirmScreen() {
    XCTAssertEqual("010 - **** - 1234", Contact(id: "1", name: "이서연", phone: "01000001234").displayMaskedPhone)
    XCTAssertEqual("02 - **** - 5678", PhoneNumbers.displayMasked("02-1234-5678"))
    XCTAssertEqual("****1234", PhoneNumbers.displayMasked("1234"))
  }
}

final class GeoTests: XCTestCase {
  private let origin = LatLng(37.5555, 126.9390)

  func testOffsetThenDistance_roundTrips() {
    let north = Geo.offset(origin, east: 0, north: 40)
    XCTAssertEqual(40.0, Geo.distanceMeters(origin, north), accuracy: 0.1)
    let east = Geo.offset(origin, east: 300, north: 0)
    XCTAssertEqual(300.0, Geo.distanceMeters(origin, east), accuracy: 0.5)
  }

  func testPointAlong_walksThroughCorners() {
    let corner = Geo.offset(origin, east: 100, north: 0)
    let end = Geo.offset(corner, east: 0, north: 100)
    let path = [origin, corner, end]
    XCTAssertEqual(200.0, Geo.pathLengthMeters(path), accuracy: 0.5)
    XCTAssertEqual(0.0, Geo.distanceMeters(Geo.pointAlong(path, meters: 150), Geo.offset(corner, east: 0, north: 50)), accuracy: 0.5)
    XCTAssertEqual(end, Geo.pointAlong(path, meters: 999))
  }

  func testDistanceToPath_isPerpendicularDistance() {
    let a = Geo.offset(origin, east: -50, north: 0)
    let b = Geo.offset(origin, east: 50, north: 0)
    let p = Geo.offset(origin, east: 10, north: 12)
    XCTAssertEqual(12.0, Geo.distanceToPathMeters(p, [a, b]), accuracy: 0.2)
  }

  func testCircle_ringAroundCenterAtRadius() {
    let ring = Geo.circle(origin, radiusMeters: 10, steps: 24)
    XCTAssertEqual(25, ring.count)
    XCTAssertEqual(ring.first, ring.last)
    for point in ring {
      XCTAssertEqual(10.0, Geo.distanceMeters(origin, point), accuracy: 0.05)
    }
  }
}

final class MapAreaTests: XCTestCase {
  private let sinchon = LatLng(37.5567, 126.9420)

  func testLoadsABitMoreThanTheScreen_soSmallMovesNeedNoQuery() {
    let loaded = MapArea.around(sinchon, visibleRadiusMeters: 200)
    XCTAssertEqual(300, loaded.radiusMeters)
    XCTAssertTrue(loaded.covers(Geo.offset(sinchon, east: 50, north: 0), visibleRadiusMeters: 200))
  }

  func testMovingOutOrZoomingOut_needsANewQuery() {
    let loaded = MapArea.around(sinchon, visibleRadiusMeters: 200)
    XCTAssertFalse(loaded.covers(Geo.offset(sinchon, east: 150, north: 0), visibleRadiusMeters: 200))
    XCTAssertFalse(loaded.covers(sinchon, visibleRadiusMeters: 400))
  }

  func testQueryRadius_staysWithinServerLimit() {
    XCTAssertEqual(5_000, MapArea.around(sinchon, visibleRadiusMeters: 9_000).radiusMeters)
    XCTAssertEqual(300, MapArea.around(sinchon, visibleRadiusMeters: 20).radiusMeters)
  }
}

final class PickupZonesTests: XCTestCase {
  private let pin = LatLng(37.5567, 126.942)

  private func stop(_ id: String, north: Double, east: Double = 0) -> RestrictedZone {
    RestrictedZone(id: id, name: id, rule: "절대 주정차 금지 · 상시", path: [Geo.offset(pin, east: east, north: north)])
  }

  func testAround_keepsOnlyZonesNearThePickup() {
    let zones = [stop("near", north: 120), stop("edge", north: 305), stop("far", north: 600)]
    XCTAssertEqual(["near", "edge"], PickupZones.around(pin, zones).map(\.id))
  }

  func testAround_keepsALongZoneThatPassesNearby_evenIfItsEndsAreFar() {
    let road = RestrictedZone(
      id: "road",
      name: "신촌로",
      rule: "주정차 금지",
      path: [Geo.offset(pin, east: -700, north: 50), Geo.offset(pin, east: 700, north: 50)],
      radiusMeters: 8
    )
    XCTAssertEqual(["road"], PickupZones.around(pin, [road]).map(\.id))
  }

  func testNeedsReload_onlyWhenThePickupCircleLeavesWhatWasLoaded() {
    let loaded = PickupZones.areaFor(pin)
    XCTAssertFalse(PickupZones.needsReload(loaded, Geo.offset(pin, east: 0, north: 100)))
    XCTAssertTrue(PickupZones.needsReload(loaded, Geo.offset(pin, east: 0, north: 400)))
    XCTAssertTrue(PickupZones.needsReload(nil, pin))
  }
}

final class JosaTests: XCTestCase {
  func testHangulWithFinalConsonant_takesEuro() {
    XCTAssertEqual("연남동 OO 식당으로", Josa.ro("연남동 OO 식당"))
    XCTAssertEqual("서울역으로", Josa.ro("서울역"))
    XCTAssertEqual("광화문으로", Josa.ro("광화문"))
  }

  func testHangulWithoutFinalConsonantOrRieul_takesRo() {
    XCTAssertEqual("홍대입구로", Josa.ro("홍대입구"))
    XCTAssertEqual("명동길로", Josa.ro("명동길"))
  }

  func testLatinAndDigits_followHowTheyAreRead() {
    XCTAssertEqual("Starbucks로", Josa.ro("Starbucks"))
    XCTAssertEqual("GS25로", Josa.ro("GS25"))
    XCTAssertEqual("Hotel로", Josa.ro("Hotel"))
    XCTAssertEqual("Station으로", Josa.ro("Station"))
    XCTAssertEqual("Museum으로", Josa.ro("Museum"))
    XCTAssertEqual("3번 출구 13으로", Josa.ro("3번 출구 13"))
    XCTAssertEqual("Bundang으로", Josa.ro("Bundang"))
    XCTAssertEqual("Parking으로", Josa.ro("Parking"))
  }

  func testTrailingBracketsAndPunctuation_areSkipped() {
    XCTAssertEqual("스타벅스(신촌점)으로", Josa.ro("스타벅스(신촌점)"))
    XCTAssertEqual("CU 신촌.으로", Josa.ro("CU 신촌."))
    XCTAssertEqual("", Josa.ro(""))
  }
}
