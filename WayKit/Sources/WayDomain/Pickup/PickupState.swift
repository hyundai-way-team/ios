public enum PickupPolicy {
  public static let waitSeconds = 60
  public static let callOfferRemainingSeconds = 15
  public static let arrivingSoonSeconds = 300
  public static let etaResendThresholdSeconds = 180
  public static let driverReportIntervalMillis: Int64 = 5_000
  public static let connectAfterBoardingSeconds = 5
}

public enum PickupPhase: String, Hashable, Sendable {
  case driving = "DRIVING"
  case waiting = "WAITING"
  case boarded = "BOARDED"
}

public struct PickupState: Hashable, Sendable {
  public var id: String
  public var shareUrl: String
  public var plan: PickupPlan
  public var startedAtMillis: Int64
  public var arrivalAtMillis: Int64
  public var phase: PickupPhase
  public var carLocation: LatLng?
  public var remainingSeconds: Int?
  public var remainingMeters: Int?
  public var notifiedArrivalAtMillis: Int64
  public var etaChangeNotices: Int
  public var passenger: PassengerStatus
  public var arrivingSoonSent: Bool
  public var arrivedAtMillis: Int64?
  public var callOffered: Bool
  public var boardedAtMillis: Int64?
  public var boardingSource: BoardingSource?
  public var lastAnnouncement: SpokenAnnouncement?
  public var nextTurn: TurnInstruction?
  public var nextCanceled: Bool
  public var destinationTripSeconds: Int?
  public var destinationArrivalAtMillis: Int64?

  public init(
    id: String,
    shareUrl: String,
    plan: PickupPlan,
    startedAtMillis: Int64,
    arrivalAtMillis: Int64,
    phase: PickupPhase = .driving,
    carLocation: LatLng? = nil,
    remainingSeconds: Int?? = nil,
    remainingMeters: Int?? = nil,
    notifiedArrivalAtMillis: Int64? = nil,
    etaChangeNotices: Int = 0,
    passenger: PassengerStatus = PassengerStatus(),
    arrivingSoonSent: Bool = false,
    arrivedAtMillis: Int64? = nil,
    callOffered: Bool = false,
    boardedAtMillis: Int64? = nil,
    boardingSource: BoardingSource? = nil,
    lastAnnouncement: SpokenAnnouncement? = nil,
    nextTurn: TurnInstruction? = nil,
    nextCanceled: Bool = false,
    destinationTripSeconds: Int? = nil,
    destinationArrivalAtMillis: Int64? = nil
  ) {
    self.id = id
    self.shareUrl = shareUrl
    self.plan = plan
    self.startedAtMillis = startedAtMillis
    self.arrivalAtMillis = arrivalAtMillis
    self.phase = phase
    self.carLocation = carLocation
    self.remainingSeconds = remainingSeconds ?? plan.route.durationSeconds
    self.remainingMeters = remainingMeters ?? plan.route.distanceMeters
    self.notifiedArrivalAtMillis = notifiedArrivalAtMillis ?? arrivalAtMillis
    self.etaChangeNotices = etaChangeNotices
    self.passenger = passenger
    self.arrivingSoonSent = arrivingSoonSent
    self.arrivedAtMillis = arrivedAtMillis
    self.callOffered = callOffered
    self.boardedAtMillis = boardedAtMillis
    self.boardingSource = boardingSource
    self.lastAnnouncement = lastAnnouncement
    self.nextTurn = nextTurn
    self.nextCanceled = nextCanceled
    self.destinationTripSeconds = destinationTripSeconds
    self.destinationArrivalAtMillis = destinationArrivalAtMillis
  }

  public var isBoarded: Bool { phase == .boarded }

  public func waitRemainingMillis(_ nowMillis: Int64) -> Int64? {
    guard let arrived = arrivedAtMillis, phase == .waiting else { return nil }
    return max(arrived + Int64(PickupPolicy.waitSeconds) * 1000 - nowMillis, 0)
  }

  public func connectRemainingMillis(_ nowMillis: Int64) -> Int64? {
    guard let boarded = boardedAtMillis, isBoarded, !nextCanceled else { return nil }
    return max(boarded + Int64(PickupPolicy.connectAfterBoardingSeconds) * 1000 - nowMillis, 0)
  }

  public var passengerDistanceMeters: Int? {
    passenger.location.map { Geo.distanceMeters($0, plan.pickupPoint.location).roundedInt() }
  }

  public var waitedSeconds: Int? {
    guard let arrived = arrivedAtMillis, let boarded = boardedAtMillis else { return nil }
    return max(Int((boarded - arrived) / 1000), 0)
  }
}
