public enum PickupEvent: Hashable, Sendable {
  case nav(NavEvent)
  case passenger(PassengerStatus)
  case boarded(atMillis: Int64, source: BoardingSource)
  case tick(nowMillis: Int64)
}

public enum PickupEffect: Hashable, Sendable {
  case announce(Announcement)
  case offerCall(passenger: Contact)
  case notifyEtaChanged(previousArrivalAtMillis: Int64, arrivalAtMillis: Int64)
  case notifyArrivingSoon(arrivalAtMillis: Int64)
  case reportArrived(atMillis: Int64)
  case complete(PickupOutcome)

  public var announcement: Announcement? {
    switch self {
    case .announce(let announcement): announcement
    case .offerCall(let passenger): .callOffer(passenger)
    default: nil
    }
  }
}

public struct Transition: Hashable, Sendable {
  public let state: PickupState
  public let effects: [PickupEffect]

  public init(_ state: PickupState, _ effects: [PickupEffect] = []) {
    self.state = state
    self.effects = effects
  }
}

public enum PickupRules {
  public static func reduce(_ state: PickupState, _ event: PickupEvent, nowMillis: Int64) -> Transition {
    if state.isBoarded { return Transition(state) }
    switch event {
    case .nav(let nav):
      switch nav {
      case .progress(let location, let remainingSeconds, let remainingMeters, let arrivalAtMillis):
        return onProgress(state, location, remainingSeconds, remainingMeters, arrivalAtMillis, now: nowMillis)
      case .arrived(let atMillis):
        return onArrived(state, at: atMillis)
      case .turn(let instruction):
        guard state.phase == .driving else { return Transition(state) }
        var next = state
        next.nextTurn = instruction
        return Transition(next)
      }
    case .passenger(let status):
      return onPassenger(state, status, now: nowMillis)
    case .boarded(let atMillis, let source):
      return onBoarded(state, at: atMillis, source: source, now: nowMillis)
    case .tick(let now):
      return onTick(state, now: now)
    }
  }

  private static func onProgress(
    _ state: PickupState,
    _ location: LatLng?,
    _ remainingSeconds: Int,
    _ remainingMeters: Int,
    _ arrivalAtMillis: Int64,
    now: Int64
  ) -> Transition {
    guard state.phase == .driving else { return Transition(state) }
    var next = state
    next.carLocation = location ?? state.carLocation
    next.remainingSeconds = remainingSeconds
    next.remainingMeters = remainingMeters
    next.arrivalAtMillis = arrivalAtMillis
    var effects: [PickupEffect] = []

    let moved = abs(arrivalAtMillis - state.notifiedArrivalAtMillis)
    if moved >= Int64(PickupPolicy.etaResendThresholdSeconds) * 1000 {
      effects.append(.notifyEtaChanged(previousArrivalAtMillis: state.notifiedArrivalAtMillis, arrivalAtMillis: arrivalAtMillis))
      next.notifiedArrivalAtMillis = arrivalAtMillis
      next.etaChangeNotices = state.etaChangeNotices + 1
    }

    if !state.arrivingSoonSent && remainingSeconds <= PickupPolicy.arrivingSoonSeconds {
      let said = Announcement.arrivingSoonSent(state.plan.passenger)
      effects.append(.notifyArrivingSoon(arrivalAtMillis: arrivalAtMillis))
      effects.append(.announce(said))
      next.arrivingSoonSent = true
      next.lastAnnouncement = SpokenAnnouncement(said, atMillis: now)
    }
    return Transition(next, effects)
  }

  private static func onArrived(_ state: PickupState, at: Int64) -> Transition {
    guard state.phase == .driving else { return Transition(state) }
    var next = state
    next.phase = .waiting
    next.arrivedAtMillis = at
    next.remainingSeconds = 0
    next.remainingMeters = 0
    next.nextTurn = nil
    return Transition(next, [.reportArrived(atMillis: at)])
  }

  private static func onPassenger(_ state: PickupState, _ status: PassengerStatus, now: Int64) -> Transition {
    var said: [Announcement] = []
    if !state.passenger.linkOpened && status.linkOpened { said.append(.linkChecked(state.plan.passenger)) }
    if !state.passenger.late && status.late { said.append(.passengerLate(state.plan.passenger)) }
    var next = state
    next.passenger = status
    guard let last = said.last else { return Transition(next) }
    next.lastAnnouncement = SpokenAnnouncement(last, atMillis: now)
    return Transition(next, said.map { .announce($0) })
  }

  private static func onTick(_ state: PickupState, now: Int64) -> Transition {
    guard state.phase == .waiting, !state.callOffered, let remaining = state.waitRemainingMillis(now) else { return Transition(state) }
    guard remaining <= Int64(PickupPolicy.callOfferRemainingSeconds) * 1000 else { return Transition(state) }
    var next = state
    next.callOffered = true
    next.lastAnnouncement = SpokenAnnouncement(.callOffer(state.plan.passenger), atMillis: now)
    return Transition(next, [.offerCall(passenger: state.plan.passenger)])
  }

  private static func onBoarded(_ state: PickupState, at: Int64, source: BoardingSource, now: Int64) -> Transition {
    let said = Announcement.boarded(destinationName: state.plan.destination?.name)
    var next = state
    next.phase = .boarded
    next.boardedAtMillis = at
    next.boardingSource = source
    next.lastAnnouncement = SpokenAnnouncement(said, atMillis: now)
    let outcome = PickupOutcome(boarded: true, boardedAtMillis: at, waitedSeconds: next.waitedSeconds, pickupLocationChanges: 0, boardingSource: source)
    return Transition(next, [.complete(outcome), .announce(said)])
  }
}
