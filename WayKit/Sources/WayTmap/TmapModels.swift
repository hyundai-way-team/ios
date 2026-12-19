import Foundation
import WayDomain

public struct TmapRoute: Hashable, Sendable {
  public let meters: Int
  public let seconds: Int
  public let path: [LatLng]
  public let turns: [TmapTurn]

  public init(meters: Int, seconds: Int, path: [LatLng], turns: [TmapTurn]) {
    self.meters = meters
    self.seconds = seconds
    self.path = path
    self.turns = turns
  }

  public var preview: RoutePreview { RoutePreview(distanceMeters: meters, durationSeconds: seconds, path: path) }
}

public struct TmapTurn: Hashable, Sendable {
  public let location: LatLng
  public let pathIndex: Int
  public let turnType: Int
  public let description: String
  public let road: String

  public init(location: LatLng, pathIndex: Int, turnType: Int, description: String, road: String) {
    self.location = location
    self.pathIndex = pathIndex
    self.turnType = turnType
    self.description = description
    self.road = road
  }

  public var kind: TurnKind { Self.kind(turnType) }

  public static func kind(_ turnType: Int) -> TurnKind {
    switch turnType {
    case 11: .straight
    case 12, 16: .left
    case 17: .keepLeft
    case 13, 19: .right
    case 18: .keepRight
    case 14: .uTurn
    default: .other
    }
  }

  public static func isGuidance(_ turnType: Int) -> Bool {
    !(1...7).contains(turnType) && turnType != 200
  }
}

public struct TmapPoi: Hashable, Sendable {
  public let id: String
  public let name: String
  public let address: String
  public let roadAddress: String?
  public let front: LatLng?
  public let center: LatLng?

  public init(id: String, name: String, address: String, roadAddress: String?, front: LatLng?, center: LatLng?) {
    self.id = id
    self.name = name
    self.address = address
    self.roadAddress = roadAddress
    self.front = front
    self.center = center
  }

  public var location: LatLng? { front ?? center }
}

public struct TmapAddress: Hashable, Sendable {
  public let full: String
  public let cityDo: String
  public let guGun: String
  public let eupMyun: String
  public let legalDong: String
  public let ri: String
  public let bunji: String
  public let roadName: String
  public let buildingIndex: String
  public let buildingName: String
  public let mappingDistance: Double?

  public init(
    full: String = "",
    cityDo: String = "",
    guGun: String = "",
    eupMyun: String = "",
    legalDong: String = "",
    ri: String = "",
    bunji: String = "",
    roadName: String = "",
    buildingIndex: String = "",
    buildingName: String = "",
    mappingDistance: Double? = nil
  ) {
    self.full = full
    self.cityDo = cityDo
    self.guGun = guGun
    self.eupMyun = eupMyun
    self.legalDong = legalDong
    self.ri = ri
    self.bunji = bunji
    self.roadName = roadName
    self.buildingIndex = buildingIndex
    self.buildingName = buildingName
    self.mappingDistance = mappingDistance
  }

  public var road: String? {
    guard !roadName.isEmpty else { return nil }
    return Self.join([roadName, buildingIndex])
  }

  public var lot: String? {
    let area = Self.join([eupMyun, legalDong, ri])
    guard !area.isEmpty else { return nil }
    return Self.join([area, bunji])
  }

  public var roadAddress: String? { road.map { Self.join([cityDo, guGun, $0]) } }

  public var lotAddress: String? { lot.map { Self.join([cityDo, guGun, $0]) } }

  public var isEmpty: Bool { roadAddress == nil && lotAddress == nil && full.isEmpty }

  static func join(_ parts: [String]) -> String {
    parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
  }
}

public struct TmapErrorBody: Hashable, Sendable {
  public let id: String
  public let category: String
  public let code: String
  public let message: String

  public static func parse(_ data: Data) -> TmapErrorBody? {
    guard let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data), let error = envelope.error else { return nil }
    return TmapErrorBody(id: error.id ?? "", category: error.category ?? "", code: error.code ?? "", message: error.message ?? "")
  }

  private struct ErrorEnvelope: Decodable {
    let error: ErrorFields?
  }

  private struct ErrorFields: Decodable {
    let id: String?
    let category: String?
    let code: String?
    let message: String?

    enum CodingKeys: String, CodingKey { case id, category, code, message }

    init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = c.lenientString(.id)
      category = c.lenientString(.category)
      code = c.lenientString(.code)
      message = c.lenientString(.message)
    }
  }
}

public enum TmapResponses {
  public static func route(_ data: Data) -> TmapResult<TmapRoute> {
    guard let route = TmapParse.route(data) else { return .unavailable(.parse) }
    return .found(route)
  }

  public static func pois(_ data: Data) -> TmapResult<[TmapPoi]> {
    guard let pois = TmapParse.pois(data) else { return .unavailable(.parse) }
    return pois.isEmpty ? .empty : .found(pois)
  }

  public static func address(_ data: Data) -> TmapResult<TmapAddress> {
    TmapParse.address(data)
  }
}

enum TmapParse {
  static let maxTotalMeters = 5_000_000.0
  static let maxTotalSeconds = 864_000.0

  static func route(_ data: Data) -> TmapRoute? {
    guard let collection = try? JSONDecoder().decode(FeatureCollection.self, from: data) else { return nil }
    let features = collection.features.compactMap(\.value)
    let properties = features.compactMap(\.properties)
    let summary = properties.first { ["S", "SP"].contains($0.pointType) && $0.hasTotals }
      ?? properties.first(where: \.hasTotals)
    guard let summary, let meters = summary.totalDistance, let seconds = summary.totalTime,
          (0..<maxTotalMeters).contains(meters), (0..<maxTotalSeconds).contains(seconds) else { return nil }

    var path: [LatLng] = []
    for feature in features {
      guard case .lineString(let points) = feature.geometry else { continue }
      for point in points where point != path.last {
        path.append(point)
      }
    }

    var turns: [TmapTurn] = []
    var searchFrom = 0
    for feature in features {
      guard case .point(let location) = feature.geometry, let properties = feature.properties, let turnType = properties.turnType else { continue }
      guard TmapTurn.isGuidance(turnType) else { continue }
      let index = pathIndex(of: location, in: path, from: searchFrom)
      searchFrom = index
      let road = [properties.nextRoadName, properties.name].compactMap { $0 }.first { !$0.isEmpty } ?? ""
      turns.append(TmapTurn(location: location, pathIndex: index, turnType: turnType, description: properties.description ?? "", road: road))
    }
    return TmapRoute(meters: meters.roundedInt(), seconds: seconds.roundedInt(), path: path, turns: turns)
  }

  static func pois(_ data: Data) -> [TmapPoi]? {
    guard let response = try? JSONDecoder().decode(PoiResponse.self, from: data) else { return nil }
    return (response.searchPoiInfo?.pois?.poi ?? []).compactMap(\.value).compactMap { poi in
      guard let name = poi.name, !name.isEmpty else { return nil }
      let front = point(poi.frontLat, poi.frontLon)
      let center = point(poi.noorLat, poi.noorLon)
      guard let location = front ?? center else { return nil }
      let address = TmapAddress.join([poi.upperAddrName ?? "", poi.middleAddrName ?? "", poi.lowerAddrName ?? "", poi.detailAddrName ?? "", lotNumber(poi.firstNo, poi.secondNo)])
      let roadAddress = poi.newAddressList?.newAddress?.compactMap(\.value).compactMap(\.fullAddressRoad).first { !$0.isEmpty }
      let id = poi.id.flatMap { $0.isEmpty ? nil : $0 } ?? "\(location.latitude),\(location.longitude)"
      return TmapPoi(id: id, name: name, address: address, roadAddress: roadAddress, front: front, center: center)
    }
  }

  static func address(_ data: Data) -> TmapResult<TmapAddress> {
    guard let response = try? JSONDecoder().decode(AddressResponse.self, from: data) else { return .unavailable(.parse) }
    guard let info = response.addressInfo else { return .empty }
    let address = TmapAddress(
      full: info.fullAddress ?? "",
      cityDo: info.city_do ?? "",
      guGun: info.gu_gun ?? "",
      eupMyun: info.eup_myun ?? "",
      legalDong: info.legalDong ?? "",
      ri: info.ri ?? "",
      bunji: info.bunji ?? "",
      roadName: info.roadName ?? "",
      buildingIndex: info.buildingIndex ?? "",
      buildingName: info.buildingName ?? "",
      mappingDistance: info.mappingDistance
    )
    return address.isEmpty ? .empty : .found(address)
  }

  static func lotNumber(_ first: String?, _ second: String?) -> String {
    let first = (first ?? "").trimmingCharacters(in: .whitespaces)
    let second = (second ?? "").trimmingCharacters(in: .whitespaces)
    guard !first.isEmpty, first != "0" else { return "" }
    return second.isEmpty || second == "0" ? first : "\(first)-\(second)"
  }

  static func point(_ lat: Double?, _ lon: Double?) -> LatLng? {
    guard let lat, let lon, lat != 0, lon != 0, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
    return LatLng(lat, lon)
  }

  private static func pathIndex(of location: LatLng, in path: [LatLng], from start: Int) -> Int {
    guard !path.isEmpty else { return 0 }
    let start = min(max(start, 0), path.count - 1)
    if let exact = path[start...].firstIndex(of: location) { return exact }
    return path.indices.min { Geo.distanceMeters(path[$0], location) < Geo.distanceMeters(path[$1], location) } ?? 0
  }
}

struct Lossy<T: Decodable>: Decodable {
  let value: T?

  init(from decoder: any Decoder) throws {
    value = try? T(from: decoder)
  }
}

struct LenientNumber: Decodable {
  let value: Double?

  init(from decoder: any Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      value = nil
    } else if let number = try? c.decode(Double.self) {
      value = number.isFinite ? number : nil
    } else if let text = try? c.decode(String.self) {
      value = Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil }
    } else {
      value = nil
    }
  }
}

struct LenientText: Decodable {
  let value: String?

  init(from decoder: any Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      value = nil
    } else if let text = try? c.decode(String.self) {
      value = text
    } else if let number = try? c.decode(Int64.self) {
      value = String(number)
    } else if let number = try? c.decode(Double.self) {
      value = String(number)
    } else if let flag = try? c.decode(Bool.self) {
      value = String(flag)
    } else {
      value = nil
    }
  }
}

extension KeyedDecodingContainer {
  func lenientDouble(_ key: Key) -> Double? {
    ((try? decodeIfPresent(LenientNumber.self, forKey: key)) ?? nil)?.value
  }

  func lenientInt(_ key: Key) -> Int? {
    guard let number = lenientDouble(key), number.isFinite, abs(number) < Double(Int32.max) else { return nil }
    return Int(number.rounded())
  }

  func lenientString(_ key: Key) -> String? {
    ((try? decodeIfPresent(LenientText.self, forKey: key)) ?? nil)?.value
  }
}

struct FeatureCollection: Decodable {
  let features: [Lossy<Feature>]
}

struct Feature: Decodable {
  let geometry: Geometry?
  let properties: FeatureProperties?

  enum CodingKeys: String, CodingKey { case geometry, properties }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    geometry = (try? c.decodeIfPresent(Geometry.self, forKey: .geometry)) ?? nil
    properties = (try? c.decodeIfPresent(FeatureProperties.self, forKey: .properties)) ?? nil
  }
}

enum Geometry: Decodable {
  case point(LatLng)
  case lineString([LatLng])
  case other

  enum CodingKeys: String, CodingKey { case type, coordinates }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    switch c.lenientString(.type) {
    case "Point":
      let xy = try c.decode([LenientNumber].self, forKey: .coordinates)
      guard let point = Self.latLng(xy) else { throw DecodingError.dataCorruptedError(forKey: .coordinates, in: c, debugDescription: "좌표") }
      self = .point(point)
    case "LineString":
      let points = try c.decode([[LenientNumber]].self, forKey: .coordinates)
      self = .lineString(points.compactMap(Self.latLng))
    default:
      self = .other
    }
  }

  private static func latLng(_ xy: [LenientNumber]) -> LatLng? {
    guard xy.count >= 2, let x = xy[0].value, let y = xy[1].value, (-90...90).contains(y), (-180...180).contains(x) else { return nil }
    return LatLng(y, x)
  }
}

struct FeatureProperties: Decodable {
  let totalDistance: Double?
  let totalTime: Double?
  let pointType: String?
  let turnType: Int?
  let name: String?
  let description: String?
  let nextRoadName: String?

  var hasTotals: Bool { totalDistance != nil && totalTime != nil }

  enum CodingKeys: String, CodingKey { case totalDistance, totalTime, pointType, turnType, name, description, nextRoadName }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    totalDistance = c.lenientDouble(.totalDistance)
    totalTime = c.lenientDouble(.totalTime)
    pointType = c.lenientString(.pointType)
    turnType = c.lenientInt(.turnType)
    name = c.lenientString(.name)
    description = c.lenientString(.description)
    nextRoadName = c.lenientString(.nextRoadName)
  }
}

struct PoiResponse: Decodable {
  let searchPoiInfo: SearchPoiInfo?

  struct SearchPoiInfo: Decodable {
    let pois: Pois?
  }

  struct Pois: Decodable {
    let poi: [Lossy<Poi>]?
  }

  struct Poi: Decodable {
    let id: String?
    let name: String?
    let frontLat: Double?
    let frontLon: Double?
    let noorLat: Double?
    let noorLon: Double?
    let upperAddrName: String?
    let middleAddrName: String?
    let lowerAddrName: String?
    let detailAddrName: String?
    let firstNo: String?
    let secondNo: String?
    let newAddressList: NewAddressList?

    enum CodingKeys: String, CodingKey {
      case id, name, frontLat, frontLon, noorLat, noorLon, upperAddrName, middleAddrName, lowerAddrName, detailAddrName, firstNo, secondNo, newAddressList
    }

    init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = c.lenientString(.id)
      name = c.lenientString(.name)
      frontLat = c.lenientDouble(.frontLat)
      frontLon = c.lenientDouble(.frontLon)
      noorLat = c.lenientDouble(.noorLat)
      noorLon = c.lenientDouble(.noorLon)
      upperAddrName = c.lenientString(.upperAddrName)
      middleAddrName = c.lenientString(.middleAddrName)
      lowerAddrName = c.lenientString(.lowerAddrName)
      detailAddrName = c.lenientString(.detailAddrName)
      firstNo = c.lenientString(.firstNo)
      secondNo = c.lenientString(.secondNo)
      newAddressList = (try? c.decodeIfPresent(NewAddressList.self, forKey: .newAddressList)) ?? nil
    }
  }

  struct NewAddressList: Decodable {
    let newAddress: [Lossy<NewAddress>]?
  }

  struct NewAddress: Decodable {
    let fullAddressRoad: String?

    enum CodingKeys: String, CodingKey { case fullAddressRoad }

    init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      fullAddressRoad = c.lenientString(.fullAddressRoad)
    }
  }
}

struct AddressResponse: Decodable {
  let addressInfo: AddressInfo?

  struct AddressInfo: Decodable {
    let fullAddress: String?
    let city_do: String?
    let gu_gun: String?
    let eup_myun: String?
    let legalDong: String?
    let ri: String?
    let bunji: String?
    let roadName: String?
    let buildingIndex: String?
    let buildingName: String?
    let mappingDistance: Double?

    enum CodingKeys: String, CodingKey {
      case fullAddress, city_do, gu_gun, eup_myun, legalDong, ri, bunji, roadName, buildingIndex, buildingName, mappingDistance
    }

    init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      fullAddress = c.lenientString(.fullAddress)
      city_do = c.lenientString(.city_do)
      gu_gun = c.lenientString(.gu_gun)
      eup_myun = c.lenientString(.eup_myun)
      legalDong = c.lenientString(.legalDong)
      ri = c.lenientString(.ri)
      bunji = c.lenientString(.bunji)
      roadName = c.lenientString(.roadName)
      buildingIndex = c.lenientString(.buildingIndex)
      buildingName = c.lenientString(.buildingName)
      mappingDistance = c.lenientDouble(.mappingDistance)
    }
  }
}
