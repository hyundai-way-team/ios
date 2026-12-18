import Foundation
import WayData

public struct PassengerView: Codable, Hashable, Sendable {
  public enum Phase: String, Codable, Hashable, Sendable {
    case enRoute = "EN_ROUTE"
    case arrivingSoon = "ARRIVING_SOON"
    case arrived = "ARRIVED"
    case boarded = "BOARDED"
    case closed = "CLOSED"

    public var isEnded: Bool { self == .boarded || self == .closed }
  }

  public struct Vehicle: Codable, Hashable, Sendable {
    public let description: String
    public let plateNumber: String

    public init(description: String, plateNumber: String) {
      self.description = description
      self.plateNumber = plateNumber
    }
  }

  public struct Spot: Codable, Hashable, Sendable {
    public let location: LatLngDto
    public let title: String
    public let detail: String

    public init(location: LatLngDto, title: String, detail: String) {
      self.location = location
      self.title = title
      self.detail = detail
    }
  }

  public struct Car: Codable, Hashable, Sendable {
    public let location: LatLngDto?
    public let remainingSeconds: Int
    public let remainingMeters: Int
    public let updatedAt: Int64

    public init(location: LatLngDto?, remainingSeconds: Int, remainingMeters: Int, updatedAt: Int64) {
      self.location = location
      self.remainingSeconds = remainingSeconds
      self.remainingMeters = remainingMeters
      self.updatedAt = updatedAt
    }
  }

  public struct EtaChange: Codable, Hashable, Sendable {
    public let from: Int64
    public let to: Int64
  }

  public struct Timer: Codable, Hashable, Sendable {
    public let startedAt: Int64
    public let endsAt: Int64
    public let waitSeconds: Int

    public init(startedAt: Int64, endsAt: Int64, waitSeconds: Int) {
      self.startedAt = startedAt
      self.endsAt = endsAt
      self.waitSeconds = waitSeconds
    }
  }

  public var phase: Phase
  public var serverNow: Int64
  public var driverName: String
  public var driverCallName: String
  public var passengerCallName: String
  public var vehicle: Vehicle
  public var pickup: Spot
  public var arrivalAt: Int64
  public var car: Car?
  public var etaChange: EtaChange?
  public var timer: Timer?
  public var linkOpened: Bool
  public var sharing: String
  public var me: LatLngDto?
  public var late: Bool
  public var walk: WalkRouteResponse?
  public var walkFailed: Bool
  public var carRoute: [LatLngDto]?

  public init(
    phase: Phase,
    serverNow: Int64,
    driverName: String,
    driverCallName: String,
    passengerCallName: String,
    vehicle: Vehicle,
    pickup: Spot,
    arrivalAt: Int64,
    car: Car? = nil,
    etaChange: EtaChange? = nil,
    timer: Timer? = nil,
    linkOpened: Bool = false,
    sharing: String = SharingWire.notYet,
    me: LatLngDto? = nil,
    late: Bool = false,
    walk: WalkRouteResponse? = nil,
    walkFailed: Bool = false,
    carRoute: [LatLngDto]? = nil
  ) {
    self.phase = phase
    self.serverNow = serverNow
    self.driverName = driverName
    self.driverCallName = driverCallName
    self.passengerCallName = passengerCallName
    self.vehicle = vehicle
    self.pickup = pickup
    self.arrivalAt = arrivalAt
    self.car = car
    self.etaChange = etaChange
    self.timer = timer
    self.linkOpened = linkOpened
    self.sharing = sharing
    self.me = me
    self.late = late
    self.walk = walk
    self.walkFailed = walkFailed
    self.carRoute = carRoute
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    phase = try c.decode(Phase.self, forKey: .phase)
    serverNow = try c.decode(Int64.self, forKey: .serverNow)
    driverName = try c.decode(String.self, forKey: .driverName)
    driverCallName = try c.decode(String.self, forKey: .driverCallName)
    passengerCallName = try c.decode(String.self, forKey: .passengerCallName)
    vehicle = try c.decode(Vehicle.self, forKey: .vehicle)
    pickup = try c.decode(Spot.self, forKey: .pickup)
    arrivalAt = try c.decode(Int64.self, forKey: .arrivalAt)
    car = try c.decodeIfPresent(Car.self, forKey: .car)
    etaChange = try c.decodeIfPresent(EtaChange.self, forKey: .etaChange)
    timer = try c.decodeIfPresent(Timer.self, forKey: .timer)
    linkOpened = try c.decodeIfPresent(Bool.self, forKey: .linkOpened) ?? false
    sharing = try c.decodeIfPresent(String.self, forKey: .sharing) ?? SharingWire.notYet
    me = try c.decodeIfPresent(LatLngDto.self, forKey: .me)
    late = try c.decodeIfPresent(Bool.self, forKey: .late) ?? false
    walk = try c.decodeIfPresent(WalkRouteResponse.self, forKey: .walk)
    walkFailed = try c.decodeIfPresent(Bool.self, forKey: .walkFailed) ?? false
    carRoute = try c.decodeIfPresent([LatLngDto].self, forKey: .carRoute)
  }

  public func secondsLeft(serverNow now: Int64) -> Int {
    if let car { return car.remainingSeconds }
    return max(0, Int((Double(arrivalAt - now) / 1000).rounded()))
  }
}
