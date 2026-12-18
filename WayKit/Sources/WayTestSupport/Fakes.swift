import Foundation
import WayDomain

public struct TestError: Error, Equatable, LocalizedError {
  public let message: String

  public init(_ message: String) {
    self.message = message
  }

  public var errorDescription: String? { message }
}

@MainActor
public final class FakeNavigator: Navigator {
  public var route: RoutePreview
  public let events = EventChannel<NavEvent>()
  public var guidedTo: LatLng?
  public var stopped = 0
  public var failGuidance: (any Error)?
  public var previewed: [LatLng] = []
  public var handedOverTo: LatLng?
  public var handOvers = 0
  public var naviOpened = 0

  public init(route: RoutePreview = RoutePreview(distanceMeters: 4_000, durationSeconds: 12 * 60)) {
    self.route = route
  }

  public func currentLocation() async -> LatLng? { nil }

  public func preview(destination: LatLng, name: String) async throws -> RoutePreview {
    previewed.append(destination)
    return route
  }

  public func startGuidance(destination: LatLng, name: String, address: String) async throws {
    if let failGuidance { throw failGuidance }
    guidedTo = destination
  }

  public func stopGuidance() {
    stopped += 1
  }

  public func handOver(destination: LatLng, name: String, address: String) async throws {
    handedOverTo = destination
    handOvers += 1
  }

  public func openNavi() throws {
    naviOpened += 1
  }

  public func emit(_ event: NavEvent) {
    events.send(event)
  }
}

@MainActor
public final class FakeBoardingSensor: BoardingSensor {
  public var available: Bool? = true
  public let boardings = EventChannel<Int64>()

  public init() {}
}

@MainActor
public final class FakePickupRepository: PickupRepository {
  public var created: [(plan: PickupPlan, arrivalAtMillis: Int64)] = []
  public let passenger = ValueChannel(PassengerStatus())
  public var arrivingSoon: [Int64] = []
  public var etaChanges: [(Int64, Int64)] = []
  public var arrivals: [Int64] = []
  public var completed: [PickupOutcome] = []
  public var completedIds: [String] = []
  public var driverReports: [Int] = []
  public var driverLocations: [LatLng?] = []
  public var failCreate: FailState?
  public var failReports: FailState?

  public init() {}

  public var slowCreate: (clock: ManualClock, millis: Int64)?

  public func create(plan: PickupPlan, arrivalAtMillis: Int64) async -> ApiState<CreatedPickup> {
    if let slowCreate { try? await slowCreate.clock.sleep(milliseconds: slowCreate.millis) }
    if let failCreate { return .fail(failCreate) }
    created.append((plan, arrivalAtMillis))
    return .success(CreatedPickup(id: "p\(created.count)", shareUrl: "https://way.mock/p/\(created.count)"))
  }

  private func reported() -> ApiState<Void> {
    failReports.map { .fail($0) } ?? .success(())
  }

  public func passengerStatus(pickupId: String) -> Feed<PassengerStatus> { passenger.feed }

  public func reportDriver(pickupId: String, location: LatLng?, remainingSeconds: Int, remainingMeters: Int, arrivalAtMillis: Int64) async -> ApiState<Void> {
    driverReports.append(remainingSeconds)
    driverLocations.append(location)
    return reported()
  }

  public func notifyEtaChanged(pickupId: String, previousArrivalAtMillis: Int64, arrivalAtMillis: Int64) async -> ApiState<Void> {
    etaChanges.append((previousArrivalAtMillis, arrivalAtMillis))
    return reported()
  }

  public func notifyArrivingSoon(pickupId: String, arrivalAtMillis: Int64) async -> ApiState<Void> {
    arrivingSoon.append(arrivalAtMillis)
    return reported()
  }

  public func reportArrived(pickupId: String, arrivedAtMillis: Int64, waitSeconds: Int) async -> ApiState<Void> {
    arrivals.append(arrivedAtMillis)
    return reported()
  }

  public func complete(pickupId: String, outcome: PickupOutcome) async -> ApiState<Void> {
    completed.append(outcome)
    completedIds.append(pickupId)
    return reported()
  }
}

@MainActor
public final class FakePickupHistory: PickupHistoryRepository {
  public var saved: [PickupRecord] = []

  public init(saved: [PickupRecord] = []) {
    self.saved = saved
  }

  public func recent(limit: Int) async -> [PickupRecord] { Array(saved.reversed().prefix(limit)) }

  public func save(_ record: PickupRecord) async throws {
    saved.append(record)
  }
}

@MainActor
public final class FakePassengerMessenger: PassengerMessenger {
  public var sent: [(to: Contact, text: PassengerText)] = []

  public init() {}

  public func send(to passenger: Contact, text: PassengerText) async throws {
    sent.append((passenger, text))
  }
}

@MainActor
public final class FakePlaceRepository: PlaceRepository {
  public var description: LocationDescription

  public init(description: LocationDescription = LocationDescription(title: "골목 입구 앞", detail: "신촌로 · 도로 북쪽 인도")) {
    self.description = description
  }

  public func search(_ query: String) async -> [Place] { [] }

  public func describe(_ location: LatLng) async -> LocationDescription { description }
}

@MainActor
public final class FakeStopRestrictionRepository: StopRestrictionRepository {
  public var zones: [RestrictedZone]
  public var failure: FailState?
  public var asked: [LatLng] = []

  public init(_ zones: [RestrictedZone] = []) {
    self.zones = zones
  }

  public func zonesNear(_ location: LatLng, radiusMeters: Int) async -> ApiState<[RestrictedZone]> {
    asked.append(location)
    if let failure { return .fail(failure) }
    return .success(zones)
  }
}

public enum Fixtures {
  public static let seoyeon = Contact(id: "c1", name: "이서연", phone: "01000001234")
  public static let pickupLocation = LatLng(37.55545, 126.93900)
  public static let destination = Place(id: "p-dest", name: "연남동 00 식당", address: "서울 마포구 연남동", location: LatLng(37.5620, 126.9250))
  public static let vehicle = MyVehicle(description: "흰색 아반떼", plateNumber: "12가 3456", driverName: "김도윤")

  public static func plan(durationSeconds: Int = 12 * 60, destination: Place? = nil) -> PickupPlan {
    PickupPlan(
      passenger: seoyeon,
      place: nil,
      pickupPoint: PickupPoint(
        location: pickupLocation,
        description: LocationDescription(title: "신촌 XX 빌라 골목 입구 앞", detail: "신촌로 · 도로 북쪽 인도"),
        distanceFromPlaceMeters: 40
      ),
      restriction: .notFound,
      route: RoutePreview(distanceMeters: 4_000, durationSeconds: durationSeconds),
      vehicle: vehicle,
      destination: destination
    )
  }

  public static func state(startedAt: Int64 = 0, durationSeconds: Int = 12 * 60) -> PickupState {
    PickupState(
      id: "p1",
      shareUrl: "https://way.mock/p/1",
      plan: plan(durationSeconds: durationSeconds),
      startedAtMillis: startedAt,
      arrivalAtMillis: startedAt + Int64(durationSeconds) * 1000
    )
  }
}

@MainActor
public final class CoordinatorHarness {
  public let clock = ManualClock()
  public let repo = FakePickupRepository()
  public let history = FakePickupHistory()
  public let nav = FakeNavigator()
  public let door = FakeBoardingSensor()
  public let messenger = FakePassengerMessenger()
  public var errors: [String] = []
  public var effects: [PickupEffect] = []
  public private(set) var coordinator: PickupCoordinator!
  private var effectSubscription: Subscription?

  public init() {
    coordinator = PickupCoordinator(
      pickups: repo,
      history: history,
      navigator: nav,
      boardingSensor: door,
      messenger: messenger,
      clock: clock,
      onError: { [weak self] what, _ in self?.errors.append(what) }
    )
    effectSubscription = coordinator.effects.subscribe { [weak self] in self?.effects.append($0) }
  }

  public var now: Int64 { clock.now() }

  public func runCurrent() async { await clock.runCurrent() }

  public func advance(by millis: Int64) async { await clock.advance(by: millis) }
}
