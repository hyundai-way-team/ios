public struct LatLngDto: Codable, Hashable, Sendable {
  public let lat: Double
  public let lng: Double

  public init(lat: Double, lng: Double) {
    self.lat = lat
    self.lng = lng
  }
}

public struct CreatePickupRequest: Codable, Hashable, Sendable {
  public let passengerName: String
  public let passengerCallName: String
  public let placeName: String?
  public let pickupPoint: LatLngDto
  public let pickupTitle: String
  public let pickupDetail: String
  public let arrivalAtEpochMillis: Int64
  public let vehicleDescription: String
  public let plateNumber: String
  public let driverName: String
  public let driverCallName: String

  public init(
    passengerName: String,
    passengerCallName: String,
    placeName: String? = nil,
    pickupPoint: LatLngDto,
    pickupTitle: String,
    pickupDetail: String,
    arrivalAtEpochMillis: Int64,
    vehicleDescription: String,
    plateNumber: String,
    driverName: String,
    driverCallName: String
  ) {
    self.passengerName = passengerName
    self.passengerCallName = passengerCallName
    self.placeName = placeName
    self.pickupPoint = pickupPoint
    self.pickupTitle = pickupTitle
    self.pickupDetail = pickupDetail
    self.arrivalAtEpochMillis = arrivalAtEpochMillis
    self.vehicleDescription = vehicleDescription
    self.plateNumber = plateNumber
    self.driverName = driverName
    self.driverCallName = driverCallName
  }
}

public struct DriverStatusRequest: Codable, Hashable, Sendable {
  public let location: LatLngDto?
  public let remainingSeconds: Int
  public let remainingMeters: Int
  public let arrivalAtEpochMillis: Int64

  public init(location: LatLngDto?, remainingSeconds: Int, remainingMeters: Int, arrivalAtEpochMillis: Int64) {
    self.location = location
    self.remainingSeconds = remainingSeconds
    self.remainingMeters = remainingMeters
    self.arrivalAtEpochMillis = arrivalAtEpochMillis
  }
}

public enum NotificationType {
  public static let etaChanged = "ETA_CHANGED"
  public static let arrivingSoon = "ARRIVING_SOON"
}

public struct NotificationRequest: Codable, Hashable, Sendable {
  public let type: String
  public let arrivalAtEpochMillis: Int64
  public let previousArrivalAtEpochMillis: Int64?

  public init(type: String, arrivalAtEpochMillis: Int64, previousArrivalAtEpochMillis: Int64? = nil) {
    self.type = type
    self.arrivalAtEpochMillis = arrivalAtEpochMillis
    self.previousArrivalAtEpochMillis = previousArrivalAtEpochMillis
  }
}

public struct ArrivalRequest: Codable, Hashable, Sendable {
  public let arrivedAtEpochMillis: Int64
  public let waitSeconds: Int

  public init(arrivedAtEpochMillis: Int64, waitSeconds: Int) {
    self.arrivedAtEpochMillis = arrivedAtEpochMillis
    self.waitSeconds = waitSeconds
  }
}

public struct CompletePickupRequest: Codable, Hashable, Sendable {
  public let boarded: Bool
  public let boardedAtEpochMillis: Int64?
  public let waitedSeconds: Int?
  public let pickupLocationChanges: Int
  public let boardingSource: String?

  public init(boarded: Bool, boardedAtEpochMillis: Int64? = nil, waitedSeconds: Int? = nil, pickupLocationChanges: Int, boardingSource: String? = nil) {
    self.boarded = boarded
    self.boardedAtEpochMillis = boardedAtEpochMillis
    self.waitedSeconds = waitedSeconds
    self.pickupLocationChanges = pickupLocationChanges
    self.boardingSource = boardingSource
  }
}

public struct CreatePickupResponse: Codable, Hashable, Sendable {
  public let pickupId: String
  public let shareUrl: String

  public init(pickupId: String, shareUrl: String) {
    self.pickupId = pickupId
    self.shareUrl = shareUrl
  }
}

public struct PlaceResponse: Codable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let address: String
  public let location: LatLngDto

  public init(id: String, name: String, address: String, location: LatLngDto) {
    self.id = id
    self.name = name
    self.address = address
    self.location = location
  }
}

public struct LocationDescriptionResponse: Codable, Hashable, Sendable {
  public let title: String
  public let detail: String

  public init(title: String, detail: String) {
    self.title = title
    self.detail = detail
  }
}

public enum SharingWire {
  public static let notYet = "NOT_YET"
  public static let sharing = "SHARING"
  public static let declined = "DECLINED"
  public static let ended = "ENDED"
}

public struct WalkRouteResponse: Codable, Hashable, Sendable {
  public let path: [LatLngDto]
  public let meters: Int
  public let seconds: Int

  public init(path: [LatLngDto], meters: Int, seconds: Int) {
    self.path = path
    self.meters = meters
    self.seconds = seconds
  }
}

public struct CarRouteResponse: Codable, Hashable, Sendable {
  public let meters: Int
  public let seconds: Int
  public let source: String

  public init(meters: Int, seconds: Int, source: String) {
    self.meters = meters
    self.seconds = seconds
    self.source = source
  }
}

public struct PassengerStatusResponse: Codable, Hashable, Sendable {
  public var linkOpened: Bool
  public var sharing: String
  public var location: LatLngDto?
  public var late: Bool
  public var walk: WalkRouteResponse?

  public init(linkOpened: Bool = false, sharing: String = SharingWire.notYet, location: LatLngDto? = nil, late: Bool = false, walk: WalkRouteResponse? = nil) {
    self.linkOpened = linkOpened
    self.sharing = sharing
    self.location = location
    self.late = late
    self.walk = walk
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    linkOpened = try c.decodeIfPresent(Bool.self, forKey: .linkOpened) ?? false
    sharing = try c.decodeIfPresent(String.self, forKey: .sharing) ?? SharingWire.notYet
    location = try c.decodeIfPresent(LatLngDto.self, forKey: .location)
    late = try c.decodeIfPresent(Bool.self, forKey: .late) ?? false
    walk = try c.decodeIfPresent(WalkRouteResponse.self, forKey: .walk)
  }
}

public struct StopZoneResponse: Codable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let rule: String
  public let path: [LatLngDto]
  public let radiusMeters: Double
  public let days: [String]?
  public let startMinute: Int?
  public let endMinute: Int?

  public init(id: String, name: String, rule: String, path: [LatLngDto], radiusMeters: Double = 10.0, days: [String]? = nil, startMinute: Int? = nil, endMinute: Int? = nil) {
    self.id = id
    self.name = name
    self.rule = rule
    self.path = path
    self.radiusMeters = radiusMeters
    self.days = days
    self.startMinute = startMinute
    self.endMinute = endMinute
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    rule = try c.decode(String.self, forKey: .rule)
    path = try c.decode([LatLngDto].self, forKey: .path)
    radiusMeters = try c.decodeIfPresent(Double.self, forKey: .radiusMeters) ?? 10.0
    days = try c.decodeIfPresent([String].self, forKey: .days)
    startMinute = try c.decodeIfPresent(Int.self, forKey: .startMinute)
    endMinute = try c.decodeIfPresent(Int.self, forKey: .endMinute)
  }
}
