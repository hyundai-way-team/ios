import Foundation
import WayDomain

@MainActor
public final class SimulatedNavigator: Navigator {
  public let events = EventChannel<NavEvent>()

  private let clock: any WayClock
  private let start: LatLng
  private let speedMetersPerSecond: Double
  private let timeScale: Int
  private let tickMillis: Int64
  private let trafficAtFraction: Double
  private let trafficDelaySeconds: Int
  private let roadRoute: @Sendable (LatLng, LatLng) -> [LatLng]?
  private var location: LatLng
  private var job: Task<Void, Never>?

  public init(
    clock: any WayClock = SystemClock(),
    start: LatLng = FakeWorld.carStart,
    speedMetersPerSecond: Double = 4,
    timeScale: Int = 20,
    tickMillis: Int64 = 1_000,
    trafficAtFraction: Double = 0.15,
    trafficDelaySeconds: Int = 4 * 60,
    roadRoute: @escaping @Sendable (LatLng, LatLng) -> [LatLng]? = FakeWorld.roadRoute
  ) {
    self.clock = clock
    self.start = start
    self.speedMetersPerSecond = speedMetersPerSecond
    self.timeScale = timeScale
    self.tickMillis = tickMillis
    self.trafficAtFraction = trafficAtFraction
    self.trafficDelaySeconds = trafficDelaySeconds
    self.roadRoute = roadRoute
    location = start
  }

  public func currentLocation() async -> LatLng? { location }

  public func preview(destination: LatLng, name: String) async throws -> RoutePreview { route(from: location, to: destination) }

  public func startGuidance(destination: LatLng, name: String, address: String) async throws {
    job?.cancel()
    let route = route(from: location, to: destination)
    job = Task { [weak self] in await self?.drive(route) }
  }

  public func handOver(destination: LatLng, name: String, address: String) async throws {
    stopGuidance()
  }

  public func stopGuidance() {
    job?.cancel()
    job = nil
    location = start
  }

  public func route(from: LatLng, to: LatLng) -> RoutePreview {
    var path = roadRoute(from, to) ?? [from, LatLng(from.latitude, to.longitude), to]
    path = path.reduce(into: [LatLng]()) { kept, point in if !kept.contains(point) { kept.append(point) } }
    let meters = Geo.pathLengthMeters(path)
    return RoutePreview(distanceMeters: meters.roundedInt(), durationSeconds: (meters / speedMetersPerSecond).roundedInt(), path: path)
  }

  private func drive(_ route: RoutePreview) async {
    let path = route.path.isEmpty ? [location] : route.path
    let total = Geo.pathLengthMeters(path)
    let startedAt = clock.now()
    var elapsed = 0.0
    var travelled = 0.0
    var stuck = 0.0
    var trafficMet = false
    while true {
      do {
        try await clock.sleep(milliseconds: tickMillis)
      } catch {
        return
      }
      if Task.isCancelled { return }
      let step = Double(tickMillis) / 1000 * Double(timeScale)
      if !trafficMet && travelled >= total * trafficAtFraction {
        trafficMet = true
        stuck = Double(trafficDelaySeconds)
      }
      let stopped = min(stuck, step)
      stuck -= stopped
      let moving = min(step - stopped, (total - travelled) / speedMetersPerSecond)
      travelled = min(total, travelled + moving * speedMetersPerSecond)
      elapsed += stopped + moving
      location = Geo.pointAlong(path, meters: travelled)
      let remainingMeters = total - travelled
      let remainingSeconds = remainingMeters / speedMetersPerSecond + stuck
      let arrivalAt = startedAt + Int64((elapsed + remainingSeconds) * 1000)
      events.send(.progress(location: location, remainingSeconds: remainingSeconds.roundedInt(), remainingMeters: remainingMeters.roundedInt(), arrivalAtMillis: arrivalAt))
      if remainingMeters < 1.0 {
        events.send(.arrived(atMillis: clock.now()))
        job = nil
        return
      }
    }
  }
}
