import WayDomain

public enum FakeWorld {
  public static let sinchonRoNorth: [LatLng] = [
    LatLng(37.559084, 126.961543),
    LatLng(37.558578, 126.960899),
    LatLng(37.557608, 126.959703),
    LatLng(37.557370, 126.959150),
    LatLng(37.557332, 126.958818),
    LatLng(37.557417, 126.957321),
    LatLng(37.557489, 126.956211),
    LatLng(37.556851, 126.945852),
    LatLng(37.556673, 126.942827),
    LatLng(37.556664, 126.942580),
    LatLng(37.556588, 126.941534),
    LatLng(37.556528, 126.941029),
    LatLng(37.556120, 126.939812),
    LatLng(37.555818, 126.938825),
    LatLng(37.555363, 126.937462),
    LatLng(37.555316, 126.936690),
  ]

  public static let sinchonRoSouth: [LatLng] = [
    LatLng(37.555235, 126.936271),
    LatLng(37.555082, 126.937006),
    LatLng(37.555091, 126.937199),
    LatLng(37.556171, 126.940477),
    LatLng(37.556426, 126.941292),
    LatLng(37.556464, 126.941625),
    LatLng(37.556528, 126.942907),
    LatLng(37.556707, 126.945857),
    LatLng(37.556762, 126.947209),
    LatLng(37.557051, 126.951774),
    LatLng(37.557226, 126.954419),
    LatLng(37.557349, 126.956007),
    LatLng(37.557213, 126.958694),
  ]

  public static let carStart = sinchonRoNorth[0]
  public static let villaAlleyEntrance = LatLng(37.556700, 126.942000)
  public static let villa = Geo.offset(villaAlleyEntrance, east: 0, north: 40)
  public static let busStop = LatLng(37.556783, 126.942649)

  public static let places: [Place] = [
    Place(id: "villa", name: "신촌 XX 빌라", address: "서울 서대문구 신촌로 25길 12 (예시)", location: villa),
    Place(id: "bus-stop", name: "신촌자이엘라 버스정류장", address: "서울 서대문구 신촌로 (이대역 방면)", location: busStop),
    Place(id: "sinchon-stn", name: "신촌역 2호선", address: "서울 마포구 신촌로 지하 90", location: LatLng(37.555150, 126.936910)),
    Place(id: "ewha-stn", name: "이대역 2호선", address: "서울 마포구 신촌로 지하 180", location: LatLng(37.556775, 126.945836)),
    Place(id: "sinchon-rail", name: "신촌기차역", address: "서울 서대문구 신촌역로 30", location: LatLng(37.559781, 126.942360)),
    Place(id: "hyundai", name: "현대백화점 신촌점", address: "서울 서대문구 신촌로 83", location: LatLng(37.555970, 126.935650)),
    Place(id: "yonsei", name: "연세대학교 정문", address: "서울 서대문구 연세로 50", location: LatLng(37.560150, 126.936850)),
    Place(id: "ewha", name: "이화여자대학교 정문", address: "서울 서대문구 이화여대길 52", location: LatLng(37.559000, 126.946500)),
  ]

  public static let contacts: [Contact] = [
    Contact(id: "c-seoyeon", name: "이서연", phone: "01000001234"),
    Contact(id: "c-minjun", name: "김민준", phone: "01000005678"),
    Contact(id: "c-jiho", name: "박지호", phone: "01000009012"),
    Contact(id: "c-yuna", name: "최유나", phone: "01000003456"),
    Contact(id: "c-hajun", name: "정하준", phone: "01000007890"),
  ]

  public static func demoHistory(now: Int64) -> [PickupRecord] {
    let day: Int64 = 24 * 60 * 60 * 1000
    let villaPlace = places.first { $0.id == "villa" }!
    let hyundai = places.first { $0.id == "hyundai" }!
    return [
      PickupRecord(
        id: "demo-1",
        passenger: Contact(id: "c-seoyeon", name: "이서연", phone: "01000001234"),
        place: villaPlace,
        pickupPoint: PickupPoint(
          location: villaAlleyEntrance,
          description: LocationDescription(title: "신촌 XX 빌라 골목 입구 앞", detail: "신촌로 · 도로 북쪽(빌라 쪽) 인도"),
          distanceFromPlaceMeters: 40
        ),
        boarded: true,
        pickupLocationChanges: 0,
        waitedSeconds: 38,
        endedAtMillis: now - 2 * day
      ),
      PickupRecord(
        id: "demo-2",
        passenger: Contact(id: "c-minjun", name: "김민준", phone: "01000005678"),
        place: hyundai,
        pickupPoint: PickupPoint(
          location: LatLng(37.55560, 126.93580),
          description: LocationDescription(title: "현대백화점 신촌점 정문 앞", detail: "신촌로 · 도로 북쪽 인도"),
          distanceFromPlaceMeters: 44
        ),
        boarded: true,
        pickupLocationChanges: 0,
        waitedSeconds: 20,
        endedAtMillis: now - 5 * day
      ),
    ]
  }

  public struct Zone: Hashable, Sendable {
    public let id: String
    public let name: String
    public let rule: String
    public let path: [LatLng]
    public let radiusMeters: Double
    public let days: Set<DayOfWeek>?
    public let startMinute: Int?
    public let endMinute: Int?
  }

  public static let zones: [Zone] = [
    Zone(
      id: "bus-stop",
      name: "버스정류장",
      rule: "절대 주정차 금지 · 상시",
      path: [LatLng(37.556720, 126.942400), LatLng(37.556750, 126.942900)],
      radiusMeters: 12,
      days: nil,
      startMinute: nil,
      endMinute: nil
    ),
    Zone(
      id: "south-curb",
      name: "신촌로 남쪽 길가",
      rule: "주정차 금지 · 평일 07:00~22:00",
      path: sinchonRoSouth.filter { (126.9370...126.9470).contains($0.longitude) }.map { Geo.offset($0, east: 0, north: -8) },
      radiusMeters: 6,
      days: [.monday, .tuesday, .wednesday, .thursday, .friday],
      startMinute: 7 * 60,
      endMinute: 22 * 60
    ),
  ]

  public struct Landmark: Hashable, Sendable {
    public let title: String
    public let location: LatLng
  }

  public static let landmarks: [Landmark] = [
    Landmark(title: "신촌 XX 빌라 골목 입구 앞", location: villaAlleyEntrance),
    Landmark(title: "신촌자이엘라 버스정류장 앞", location: busStop),
    Landmark(title: "신촌역 앞", location: LatLng(37.555300, 126.937000)),
    Landmark(title: "이대역 앞", location: LatLng(37.556900, 126.945900)),
  ]

  public static func latitudeAt(_ line: [LatLng], longitude lng: Double) -> Double? {
    for (a, b) in zip(line, line.dropFirst()) {
      let lo = min(a.longitude, b.longitude)
      let hi = max(a.longitude, b.longitude)
      if (lo...hi).contains(lng) && hi > lo {
        let t = (lng - a.longitude) / (b.longitude - a.longitude)
        return a.latitude + (b.latitude - a.latitude) * t
      }
    }
    return nil
  }

  public static func roadRoute(from: LatLng, to: LatLng) -> [LatLng]? {
    let road = sinchonRoNorth
    if Geo.distanceToPathMeters(from, road) > 80 || Geo.distanceToPathMeters(to, road) > 80 { return nil }
    let start = road.indices.min { Geo.distanceMeters(road[$0], from) < Geo.distanceMeters(road[$1], from) }!
    let end = (0..<(road.count - 1)).min { Geo.distanceToPathMeters(to, [road[$0], road[$0 + 1]]) < Geo.distanceToPathMeters(to, [road[$1], road[$1 + 1]]) }!
    if end < start { return nil }
    return [from] + road[(start + 1)..<(end + 1)] + [to]
  }
}
