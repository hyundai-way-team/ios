import Foundation

public enum PickupCoordinatorError: Error, Equatable, LocalizedError {
  case alreadyActive
  case superseded

  public var errorDescription: String? {
    switch self {
    case .alreadyActive: "이미 진행 중인 픽업이 있어요"
    case .superseded: "픽업 시작이 취소됐어요"
    }
  }
}

@MainActor
public final class PickupCoordinator {
  public private(set) var state: PickupState? {
    didSet {
      if state != oldValue { stateChanges.send(state) }
    }
  }

  public let stateChanges = EventChannel<PickupState?>()

  public let effects = EventChannel<PickupEffect>()

  private let pickups: any PickupRepository
  private let history: any PickupHistoryRepository
  private let navigator: any Navigator
  private let boardingSensor: any BoardingSensor
  private let messenger: any PassengerMessenger
  private let clock: any WayClock
  private let tickMillis: Int64
  private let onError: @MainActor (String, any Error) -> Void

  private var listening: Listening?
  private var inbox: [PickupEvent] = []
  private var handling = false
  private var starting = false
  private var lastDriverReportAt: Int64?
  private var handedOver = false
  private var autoHandOver: Task<Void, Never>?

  public init(
    pickups: any PickupRepository,
    history: any PickupHistoryRepository,
    navigator: any Navigator,
    boardingSensor: any BoardingSensor,
    messenger: any PassengerMessenger,
    clock: any WayClock = SystemClock(),
    tickMillis: Int64 = 500,
    onError: @escaping @MainActor (String, any Error) -> Void = { _, _ in }
  ) {
    self.pickups = pickups
    self.history = history
    self.navigator = navigator
    self.boardingSensor = boardingSensor
    self.messenger = messenger
    self.clock = clock
    self.tickMillis = tickMillis
    self.onError = onError
  }

  public var hasActivePickup: Bool { state.map { !$0.isBoarded } ?? false }

  @discardableResult
  public func start(_ plan: PickupPlan) async throws -> PickupState {
    guard !hasActivePickup, !starting else { throw PickupCoordinatorError.alreadyActive }
    starting = true
    defer { starting = false }
    autoHandOver?.cancel()
    autoHandOver = nil
    stopListening()
    state = nil
    let listening = listen()
    let point = plan.pickupPoint
    do {
      try await navigator.startGuidance(destination: point.location, name: point.description.title, address: point.description.detail)
    } catch {
      if self.listening === listening { stopListening() }
      throw error
    }
    let now = clock.now()
    let arrival = now + Int64(plan.route.durationSeconds) * 1000
    let created: CreatedPickup
    switch await pickups.create(plan: plan, arrivalAtMillis: arrival) {
    case .success(let pickup):
      created = pickup
    case .fail(let failState):
      navigator.stopGuidance()
      if self.listening === listening { stopListening() }
      throw ApiFailure(failState)
    }
    guard self.listening === listening else {
      navigator.stopGuidance()
      let outcome = PickupOutcome(boarded: false, boardedAtMillis: nil, waitedSeconds: nil, pickupLocationChanges: 0, boardingSource: nil)
      report("픽업 취소 보고") { [pickups] in await pickups.complete(pickupId: created.id, outcome: outcome) }
      throw PickupCoordinatorError.superseded
    }
    let initial = PickupState(id: created.id, shareUrl: created.shareUrl, plan: plan, startedAtMillis: now, arrivalAtMillis: arrival)
    lastDriverReportAt = nil
    handedOver = false
    state = initial
    text(
      "출발 문자",
      initial,
      .departure(link: created.shareUrl, driverName: plan.vehicle.driverName, vehicle: plan.vehicle, pickupTitle: point.description.title, arrivalAtMillis: arrival)
    )
    listening.subscriptions.append(
      pickups.passengerStatus(pickupId: created.id).observe(
        { [weak self, weak listening] status in
          guard let self, let listening else { return }
          self.enqueue(.passenger(status), from: listening)
        },
        failure: { [weak self] error in
          self?.onError("동승자 상태", error)
        }
      )
    )
    drainInbox()
    return initial
  }

  public func confirmBoarded(_ source: BoardingSource) {
    guard let listening else { return }
    enqueue(.boarded(atMillis: clock.now(), source: source), from: listening)
  }

  public func arriveNow() {
    guard let listening else { return }
    enqueue(.nav(.arrived(atMillis: clock.now())), from: listening)
  }

  @discardableResult
  public func continueToDestination() -> Bool {
    guard let s = state, let destination = s.plan.destination, s.isBoarded, !handedOver else { return false }
    handedOver = true
    send("목적지 안내") { [navigator] in
      try await navigator.handOver(destination: destination.location, name: destination.name, address: destination.address)
    }
    return true
  }

  public func connectNext() {
    guard let s = state, s.isBoarded, !s.nextCanceled else { return }
    autoHandOver?.cancel()
    autoHandOver = nil
    if s.plan.destination != nil {
      continueToDestination()
    } else if !handedOver {
      handedOver = true
      navigator.stopGuidance()
      do {
        try navigator.openNavi()
      } catch {
        onError("기본 내비 연결", error)
      }
    }
    stopListening()
    state = nil
  }

  public func cancelNext() {
    guard var s = state, s.isBoarded, !s.nextCanceled, !handedOver else { return }
    autoHandOver?.cancel()
    autoHandOver = nil
    let said = Announcement.guidanceEnded
    s.nextCanceled = true
    s.lastAnnouncement = SpokenAnnouncement(said, atMillis: clock.now())
    state = s
    effects.send(.announce(said))
  }

  public func finish() {
    autoHandOver?.cancel()
    autoHandOver = nil
    let s = state
    if let s, s.isBoarded, !s.nextCanceled { return connectNext() }
    let wasActive = hasActivePickup || s?.nextCanceled == true
    stopListening()
    if wasActive { navigator.stopGuidance() }
    state = nil
  }

  public func cancel() {
    guard let s = state else {
      if starting { stopListening() }
      return
    }
    if s.isBoarded { return finish() }
    autoHandOver?.cancel()
    autoHandOver = nil
    stopListening()
    navigator.stopGuidance()
    let now = clock.now()
    let waited: Int? = s.phase == .waiting ? s.arrivedAtMillis.map { max(Int((now - $0) / 1000), 0) } : nil
    let outcome = PickupOutcome(boarded: false, boardedAtMillis: nil, waitedSeconds: waited, pickupLocationChanges: 0, boardingSource: nil)
    report("픽업 취소 보고") { [pickups] in await pickups.complete(pickupId: s.id, outcome: outcome) }
    state = nil
  }

  @MainActor
  private final class Listening {
    var subscriptions: [Subscription] = []
    var tasks: [Task<Void, Never>] = []

    func stop() {
      subscriptions.forEach { $0.cancel() }
      tasks.forEach { $0.cancel() }
      subscriptions.removeAll()
      tasks.removeAll()
    }
  }

  private func listen() -> Listening {
    let listening = Listening()
    self.listening = listening
    inbox.removeAll()
    listening.subscriptions.append(
      navigator.events.subscribe { [weak self, weak listening] event in
        guard let self, let listening else { return }
        self.enqueue(.nav(event), from: listening)
      }
    )
    listening.subscriptions.append(
      boardingSensor.boardings.subscribe { [weak self, weak listening] at in
        guard let self, let listening else { return }
        self.enqueue(.boarded(atMillis: at, source: .door), from: listening)
      }
    )
    let clock = self.clock
    let tickMillis = self.tickMillis
    listening.tasks.append(
      Task { [weak self, weak listening] in
        while !Task.isCancelled {
          do {
            try await clock.sleep(milliseconds: tickMillis)
          } catch {
            return
          }
          guard let self, let listening else { return }
          self.enqueue(.tick(nowMillis: clock.now()), from: listening)
        }
      }
    )
    return listening
  }

  private func stopListening() {
    listening?.stop()
    listening = nil
    inbox.removeAll()
  }

  private func enqueue(_ event: PickupEvent, from source: Listening) {
    guard listening === source else { return }
    if state == nil {
      if case .tick = event { return }
      inbox.append(event)
      return
    }
    inbox.append(event)
    drainInbox()
  }

  private func drainInbox() {
    guard !handling else { return }
    handling = true
    defer { handling = false }
    while listening != nil, state != nil, !inbox.isEmpty {
      handle(inbox.removeFirst())
    }
  }

  private func handle(_ event: PickupEvent) {
    guard let current = state else { return }
    let now = clock.now()
    let transition = PickupRules.reduce(current, event, nowMillis: now)
    let next = transition.state
    state = next
    if case .nav(.progress) = event { reportDriver(next, now: now) }
    for effect in transition.effects {
      run(next, effect)
    }
    if next.isBoarded && !current.isBoarded {
      stopListening()
      if let destination = next.plan.destination { estimateDestination(pickupId: next.id, destination: destination) }
      scheduleConnect(boardedAt: next.boardedAtMillis ?? now)
    }
  }

  private func scheduleConnect(boardedAt: Int64) {
    autoHandOver?.cancel()
    let delay = max(boardedAt + Int64(PickupPolicy.connectAfterBoardingSeconds) * 1000 - clock.now(), 0)
    let clock = self.clock
    autoHandOver = Task { [weak self] in
      do {
        try await clock.sleep(milliseconds: delay)
      } catch {
        return
      }
      guard let self, !Task.isCancelled else { return }
      self.autoHandOver = nil
      self.connectNext()
    }
  }

  private func estimateDestination(pickupId: String, destination: Place) {
    Task { [weak self, navigator, clock, onError] in
      let trip: RoutePreview
      do {
        trip = try await navigator.preview(destination: destination.location, name: destination.name)
      } catch is CancellationError {
        return
      } catch {
        onError("목적지 도착 예정", error)
        return
      }
      guard let self, var s = self.state, s.id == pickupId else { return }
      s.destinationTripSeconds = trip.durationSeconds
      s.destinationArrivalAtMillis = clock.now() + Int64(trip.durationSeconds) * 1000
      self.state = s
    }
  }

  private func reportDriver(_ state: PickupState, now: Int64) {
    if let last = lastDriverReportAt, now - last < PickupPolicy.driverReportIntervalMillis { return }
    lastDriverReportAt = now
    guard let remainingSeconds = state.remainingSeconds, let remainingMeters = state.remainingMeters else { return }
    report("차량 위치 보고") { [pickups] in
      await pickups.reportDriver(
        pickupId: state.id,
        location: state.carLocation,
        remainingSeconds: remainingSeconds,
        remainingMeters: remainingMeters,
        arrivalAtMillis: state.arrivalAtMillis
      )
    }
  }

  private func run(_ state: PickupState, _ effect: PickupEffect) {
    switch effect {
    case .announce, .offerCall:
      effects.send(effect)
    case .notifyEtaChanged(let previous, let arrival):
      text("ETA 변경 문자", state, .etaChanged(link: state.shareUrl, beforeMillis: previous, afterMillis: arrival))
      report("ETA 변경 알림") { [pickups] in
        await pickups.notifyEtaChanged(pickupId: state.id, previousArrivalAtMillis: previous, arrivalAtMillis: arrival)
      }
    case .notifyArrivingSoon(let arrival):
      text("곧 도착 문자", state, .arrivingSoon(link: state.shareUrl))
      report("곧 도착 알림") { [pickups] in await pickups.notifyArrivingSoon(pickupId: state.id, arrivalAtMillis: arrival) }
    case .reportArrived(let at):
      lastDriverReportAt = at
      let last = state.carLocation ?? state.plan.pickupPoint.location
      report("정차 위치 보고") { [pickups] in
        await pickups.reportDriver(pickupId: state.id, location: last, remainingSeconds: 0, remainingMeters: 0, arrivalAtMillis: at)
      }
      report("정차 보고") { [pickups] in
        await pickups.reportArrived(pickupId: state.id, arrivedAtMillis: at, waitSeconds: PickupPolicy.waitSeconds)
      }
    case .complete(let outcome):
      report("탑승 완료 보고") { [pickups] in await pickups.complete(pickupId: state.id, outcome: outcome) }
      let record = PickupRecords.of(state, outcome, endedAtMillis: clock.now())
      send("픽업 기록 저장") { [history] in try await history.save(record) }
    }
  }

  private func text(_ what: String, _ state: PickupState, _ text: PassengerText) {
    let passenger = state.plan.passenger
    send(what) { [messenger] in try await messenger.send(to: passenger, text: text) }
  }

  private func report(_ what: String, _ block: @escaping @MainActor () async -> ApiState<Void>) {
    send(what) { try await block().get() }
  }

  private func send(_ what: String, _ block: @escaping @MainActor () async throws -> Void) {
    let onError = self.onError
    Task {
      do {
        try await block()
      } catch is CancellationError {
      } catch {
        onError(what, error)
      }
    }
  }
}
