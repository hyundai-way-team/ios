import Foundation
import WayData
import WayDomain

@MainActor
public protocol CarScreenHost: AnyObject {
  func showHome(_ content: CarHomeContent)

  func pushInfo(_ content: CarInfoContent)

  func updateInfo(_ content: CarInfoContent)

  func showPickup(_ content: CarInfoContent)

  func popToHome()

  func presentAlert(_ content: CarAlertContent)

  func dismissAlert()

  func open(_ url: URL)
}

@MainActor
public final class CarSession {
  public enum Screen: Equatable, Sendable {
    case home
    case confirm(PickupCandidate)
    case pickup
  }

  public private(set) var screen: Screen = .home

  private let coordinator: PickupCoordinator
  private let history: any PickupHistoryRepository
  private let checkPoint: CheckPickupPointUseCase
  private let vehicles: any VehicleProfileRepository
  private let prepared: @MainActor () -> PickupCandidate?
  private let demo: PickupCandidate?
  private let vehicleReady: @MainActor () -> Bool
  private let directions: (@MainActor (LatLng, String) -> URL)?
  private let clock: any WayClock

  private weak var host: (any CarScreenHost)?
  private var home: CarHomeContent?
  private var check: PickupPointCheck?
  private var starting = false
  private var alertShown = false
  private var gate = CarRefreshGate()
  private var pendingRefresh: Task<Void, Never>?
  private var stateSubscription: Subscription?

  public init(
    coordinator: PickupCoordinator,
    history: any PickupHistoryRepository,
    checkPoint: CheckPickupPointUseCase,
    vehicles: any VehicleProfileRepository,
    prepared: @escaping @MainActor () -> PickupCandidate?,
    demo: PickupCandidate?,
    vehicleReady: @escaping @MainActor () -> Bool = { true },
    directions: (@MainActor (LatLng, String) -> URL)? = { location, _ in MapsLinks.directions(to: location) },
    clock: any WayClock = SystemClock()
  ) {
    self.coordinator = coordinator
    self.history = history
    self.checkPoint = checkPoint
    self.vehicles = vehicles
    self.prepared = prepared
    self.demo = demo
    self.vehicleReady = vehicleReady
    self.directions = directions
    self.clock = clock
  }

  public func attach(_ host: any CarScreenHost) async {
    self.host = host
    screen = .home
    home = nil
    stateSubscription?.cancel()
    stateSubscription = coordinator.stateChanges.subscribe { [weak self] state in self?.stateChanged(state) }
    await reloadHome()
    if coordinator.state != nil { showPickupScreen() }
  }

  public func detach() {
    stateSubscription?.cancel()
    stateSubscription = nil
    pendingRefresh?.cancel()
    pendingRefresh = nil
    host = nil
  }

  public func reloadHome() async {
    let records = await history.recent(limit: CarScreens.historyLimit)
    let content = CarScreens.home(prepared: prepared(), history: records, demo: demo, active: coordinator.state)
    guard content != home else { return }
    home = content
    host?.showHome(content)
  }

  public func select(_ itemId: String) async {
    guard screen == .home, let item = home?.items.first(where: { $0.id == itemId }) else { return }
    switch item.target {
    case .activePickup:
      showPickupScreen()
    case .candidate(let candidate):
      screen = .confirm(candidate)
      check = nil
      host?.pushInfo(CarScreens.confirmLoading(candidate))
      await runCheck(candidate)
    }
  }

  public func didReturnHome() {
    screen = .home
    check = nil
    pendingRefresh?.cancel()
    pendingRefresh = nil
  }

  public func perform(_ action: CarAction) async {
    switch action {
    case .start:
      await start()
    case .retryCheck:
      if case .confirm(let candidate) = screen { await runCheck(candidate) }
    case .arrived:
      coordinator.arriveNow()
      refresh(force: true)
    case .boarded:
      coordinator.confirmBoarded(.manual)
      refresh(force: true)
    case .cancelPickup:
      guard let s = coordinator.state, screen == .pickup else { return }
      alertShown = true
      host?.presentAlert(CarScreens.cancelAlert(s))
    case .confirmCancel:
      closeAlert()
      coordinator.cancel()
    case .keepPickup:
      closeAlert()
    case .call:
      if let passenger = coordinator.state?.plan.passenger, let url = CarScreens.callURL(passenger) { host?.open(url) }
    case .continueToDestination:
      coordinator.connectNext()
    case .finish:
      coordinator.finish()
    }
  }

  private func runCheck(_ candidate: PickupCandidate) async {
    do {
      let result = try await checkPoint(candidate.pickupPoint, place: candidate.place)
      guard screen == .confirm(candidate) else { return }
      check = result
      host?.updateInfo(CarScreens.confirm(candidate, check: result, now: clock.now(), vehicleMissing: !vehicleReady()))
    } catch {
      guard screen == .confirm(candidate) else { return }
      check = nil
      host?.updateInfo(CarScreens.confirmFailed(candidate, message: error.localizedDescription))
    }
  }

  private func start() async {
    guard case .confirm(let candidate) = screen, let check, check.canConfirm, vehicleReady(), !starting else { return }
    starting = true
    defer { starting = false }
    let plan = candidate.plan(check: check, vehicle: await vehicles.myVehicle())
    do {
      try await coordinator.start(plan)
      if let url = directions?(plan.pickupPoint.location, plan.pickupPoint.description.title) { host?.open(url) }
      showPickupScreen()
    } catch {
      self.check = nil
      host?.updateInfo(CarScreens.confirmFailed(candidate, message: "출발하지 못했어요. \(error.localizedDescription)"))
    }
  }

  private func showPickupScreen() {
    guard let s = coordinator.state else { return }
    screen = .pickup
    check = nil
    pendingRefresh?.cancel()
    pendingRefresh = nil
    gate.reset()
    let now = clock.now()
    host?.showPickup(CarScreens.pickup(s, now: now))
    gate.didShow(CarRefreshGate.Key(s), atMillis: now)
  }

  private func stateChanged(_ state: PickupState?) {
    if state == nil {
      pendingRefresh?.cancel()
      pendingRefresh = nil
      if screen == .pickup {
        closeAlert()
        screen = .home
        host?.popToHome()
      }
      Task { await reloadHome() }
      return
    }
    switch screen {
    case .pickup:
      refresh(force: false)
    case .home:
      if home?.items.contains(where: { $0.target == .activePickup }) != true { Task { await reloadHome() } }
    case .confirm:
      break
    }
  }

  private func refresh(force: Bool) {
    guard screen == .pickup, let s = coordinator.state else { return }
    let key = CarRefreshGate.Key(s)
    let now = clock.now()
    switch gate.decide(key, nowMillis: now, force: force) {
    case .now:
      pendingRefresh?.cancel()
      pendingRefresh = nil
      host?.updateInfo(CarScreens.pickup(s, now: now))
      gate.didShow(key, atMillis: now)
    case .later(let at):
      guard pendingRefresh == nil else { return }
      let clock = self.clock
      pendingRefresh = Task { [weak self] in
        do {
          try await clock.sleep(milliseconds: at - clock.now())
        } catch {
          return
        }
        guard let self, !Task.isCancelled else { return }
        self.pendingRefresh = nil
        self.refresh(force: false)
      }
    case .skip:
      break
    }
  }

  private func closeAlert() {
    guard alertShown else { return }
    alertShown = false
    host?.dismissAlert()
  }
}
