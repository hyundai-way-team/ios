public struct Place: Hashable, Codable, Sendable {
  public let id: String
  public let name: String
  public let address: String
  public let location: LatLng

  public init(id: String, name: String, address: String, location: LatLng) {
    self.id = id
    self.name = name
    self.address = address
    self.location = location
  }
}

public struct LocationDescription: Hashable, Codable, Sendable {
  public let title: String
  public let detail: String

  public init(title: String, detail: String) {
    self.title = title
    self.detail = detail
  }
}

public struct MyVehicle: Hashable, Codable, Sendable {
  public let description: String
  public let plateNumber: String
  public let driverName: String

  public init(description: String, plateNumber: String, driverName: String) {
    self.description = description
    self.plateNumber = plateNumber
    self.driverName = driverName
  }

  public var label: String { "\(description) · \(plateNumber)" }
}

public struct RoutePreview: Hashable, Sendable {
  public let distanceMeters: Int
  public let durationSeconds: Int
  public let path: [LatLng]

  public init(distanceMeters: Int, durationSeconds: Int, path: [LatLng] = []) {
    self.distanceMeters = distanceMeters
    self.durationSeconds = durationSeconds
    self.path = path
  }
}

public enum NavEvent: Hashable, Sendable {
  case progress(location: LatLng?, remainingSeconds: Int, remainingMeters: Int, arrivalAtMillis: Int64)
  case arrived(atMillis: Int64)
  case turn(TurnInstruction)
}

public struct TurnInstruction: Hashable, Sendable {
  public let kind: TurnKind
  public let distanceMeters: Int
  public let road: String

  public init(kind: TurnKind, distanceMeters: Int, road: String) {
    self.kind = kind
    self.distanceMeters = distanceMeters
    self.road = road
  }
}

public enum TurnKind: String, Sendable {
  case straight = "직진"
  case right = "우회전"
  case left = "좌회전"
  case keepRight = "오른쪽 방향"
  case keepLeft = "왼쪽 방향"
  case uTurn = "유턴"
  case other = "안내"

  public var label: String { rawValue }
}

public enum LocationSharing: String, Hashable, Sendable {
  case notYet = "NOT_YET"
  case sharing = "SHARING"
  case declined = "DECLINED"
  case ended = "ENDED"
}

public struct WalkRoute: Hashable, Sendable {
  public let path: [LatLng]
  public let meters: Int
  public let seconds: Int

  public init(path: [LatLng], meters: Int, seconds: Int) {
    self.path = path
    self.meters = meters
    self.seconds = seconds
  }
}

public struct PassengerStatus: Hashable, Sendable {
  public var linkOpened: Bool
  public var sharing: LocationSharing
  public var location: LatLng?
  public var late: Bool
  public var walk: WalkRoute?

  public init(linkOpened: Bool = false, sharing: LocationSharing = .notYet, location: LatLng? = nil, late: Bool = false, walk: WalkRoute? = nil) {
    self.linkOpened = linkOpened
    self.sharing = sharing
    self.location = location
    self.late = late
    self.walk = walk
  }
}

public enum PassengerText: Hashable, Sendable {
  case departure(link: String, driverName: String, vehicle: MyVehicle, pickupTitle: String, arrivalAtMillis: Int64)
  case etaChanged(link: String, beforeMillis: Int64, afterMillis: Int64)
  case arrivingSoon(link: String)

  public var link: String {
    switch self {
    case .departure(let link, _, _, _, _), .etaChanged(let link, _, _), .arrivingSoon(let link): link
    }
  }
}

public struct CreatedPickup: Hashable, Sendable {
  public let id: String
  public let shareUrl: String

  public init(id: String, shareUrl: String) {
    self.id = id
    self.shareUrl = shareUrl
  }
}

public struct PickupPoint: Hashable, Codable, Sendable {
  public var location: LatLng
  public var description: LocationDescription
  public var distanceFromPlaceMeters: Int?

  public init(location: LatLng, description: LocationDescription, distanceFromPlaceMeters: Int?) {
    self.location = location
    self.description = description
    self.distanceFromPlaceMeters = distanceFromPlaceMeters
  }
}

public struct PickupPlan: Hashable, Sendable {
  public var passenger: Contact
  public var place: Place?
  public var pickupPoint: PickupPoint
  public var restriction: StopRestriction
  public var route: RoutePreview
  public var vehicle: MyVehicle
  public var destination: Place?

  public init(
    passenger: Contact,
    place: Place?,
    pickupPoint: PickupPoint,
    restriction: StopRestriction,
    route: RoutePreview,
    vehicle: MyVehicle,
    destination: Place? = nil
  ) {
    self.passenger = passenger
    self.place = place
    self.pickupPoint = pickupPoint
    self.restriction = restriction
    self.route = route
    self.vehicle = vehicle
    self.destination = destination
  }
}

public enum BoardingSource: String, Hashable, Sendable {
  case door = "DOOR"
  case manual = "MANUAL"
  case voice = "VOICE"
}

public struct PickupOutcome: Hashable, Sendable {
  public let boarded: Bool
  public let boardedAtMillis: Int64?
  public let waitedSeconds: Int?
  public let pickupLocationChanges: Int
  public let boardingSource: BoardingSource?

  public init(boarded: Bool, boardedAtMillis: Int64?, waitedSeconds: Int?, pickupLocationChanges: Int, boardingSource: BoardingSource?) {
    self.boarded = boarded
    self.boardedAtMillis = boardedAtMillis
    self.waitedSeconds = waitedSeconds
    self.pickupLocationChanges = pickupLocationChanges
    self.boardingSource = boardingSource
  }
}

public struct PickupRecord: Hashable, Sendable {
  public var id: String
  public var passenger: Contact
  public var place: Place?
  public var pickupPoint: PickupPoint
  public var boarded: Bool
  public var pickupLocationChanges: Int
  public var waitedSeconds: Int?
  public var endedAtMillis: Int64

  public init(
    id: String,
    passenger: Contact,
    place: Place?,
    pickupPoint: PickupPoint,
    boarded: Bool,
    pickupLocationChanges: Int,
    waitedSeconds: Int?,
    endedAtMillis: Int64
  ) {
    self.id = id
    self.passenger = passenger
    self.place = place
    self.pickupPoint = pickupPoint
    self.boarded = boarded
    self.pickupLocationChanges = pickupLocationChanges
    self.waitedSeconds = waitedSeconds
    self.endedAtMillis = endedAtMillis
  }
}

public struct PickupPointCheck: Hashable, Sendable {
  public let point: PickupPoint
  public let route: RoutePreview
  public let arrivalAtMillis: Int64
  public let restriction: StopRestriction

  public init(point: PickupPoint, route: RoutePreview, arrivalAtMillis: Int64, restriction: StopRestriction) {
    self.point = point
    self.route = route
    self.arrivalAtMillis = arrivalAtMillis
    self.restriction = restriction
  }

  public var canConfirm: Bool {
    if case .noStopping = restriction { return false }
    return true
  }
}
