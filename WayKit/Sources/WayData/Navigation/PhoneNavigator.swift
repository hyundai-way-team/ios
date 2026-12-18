import Foundation
import WayDomain

@MainActor
public protocol LocationSource: AnyObject, Sendable {
  func currentLocation() async -> LatLng?

  func startTracking()

  func stopTracking()
}

@MainActor
public protocol NavigationHandoff: AnyObject, Sendable {
  func navigate(to destination: LatLng, name: String) throws

  func openDefaultNavigation() throws
}

public enum MapsLinks {
  public static func directions(to destination: LatLng) -> URL {
    URL(string: "maps://?daddr=\(destination.latitude),\(destination.longitude)&dirflg=d")!
  }

  public static let maps = URL(string: "maps://")!
}

public enum NavigatorError: Error, Equatable, LocalizedError {
  case noLocation

  public var errorDescription: String? {
    switch self {
    case .noLocation: "현재 위치를 알 수 없어요"
    }
  }
}

@MainActor
public final class PhoneNavigator: Navigator {
  public let events = EventChannel<NavEvent>()

  private let location: any LocationSource
  private let estimator: any RouteEstimator
  private let handoff: any NavigationHandoff
  private let clock: any WayClock
  private var tracking: Task<Void, Never>?
  private var trip: PickupTrack.Trip?
  private var refreshing: Task<Void, Never>?

  public init(location: any LocationSource, handoff: any NavigationHandoff, estimator: any RouteEstimator = StraightLineRouteEstimator(), clock: any WayClock = SystemClock()) {
    self.location = location
    self.handoff = handoff
    self.estimator = estimator
    self.clock = clock
  }

  public var isTracking: Bool { tracking != nil }

  public func currentLocation() async -> LatLng? { await location.currentLocation() }

  public func preview(destination: LatLng, name: String) async throws -> RoutePreview {
    guard let here = await location.currentLocation() else { throw NavigatorError.noLocation }
    return try await estimator.estimate(from: here, to: destination)
  }

  public func startGuidance(destination: LatLng, name: String, address: String) async throws {
    stopTracking()
    location.startTracking()
    tracking = Task { [weak self] in await self?.track(destination) }
  }

  public func stopGuidance() {
    stopTracking()
  }

  public func handOver(destination: LatLng, name: String, address: String) async throws {
    stopTracking()
    try handoff.navigate(to: destination, name: name)
  }

  public func openNavi() throws {
    try handoff.openDefaultNavigation()
  }

  private func stopTracking() {
    tracking?.cancel()
    tracking = nil
    refreshing?.cancel()
    refreshing = nil
    trip = nil
    location.stopTracking()
  }

  private func track(_ destination: LatLng) async {
    var askedAt: Int64 = 0
    while !Task.isCancelled {
      var here = await location.currentLocation()
      if Task.isCancelled { return }
      if let from = here, trip == nil {
        askedAt = clock.now()
        let route = try? await estimator.estimate(from: from, to: destination)
        if Task.isCancelled { return }
        if let route {
          trip = PickupTrack.Trip(meters: route.distanceMeters, seconds: route.durationSeconds, from: from)
        }
        if clock.now() > askedAt {
          here = await location.currentLocation() ?? from
          if Task.isCancelled { return }
        }
      } else if let from = here, refreshing == nil, clock.now() - askedAt >= estimator.refreshMillis {
        askedAt = clock.now()
        refreshing = Task { [weak self] in await self?.refresh(from: from, to: destination) }
      }
      if let progress = PickupTrack.progress(here, destination: destination, trip: trip, now: clock.now()) {
        events.send(progress)
      }
      if PickupTrack.arrived(here, destination: destination) {
        events.send(.arrived(atMillis: clock.now()))
        tracking = nil
        refreshing?.cancel()
        refreshing = nil
        return
      }
      do {
        try await clock.sleep(milliseconds: PickupTrack.pollMillis)
      } catch {
        return
      }
    }
  }

  private func refresh(from: LatLng, to destination: LatLng) async {
    let route = try? await estimator.estimate(from: from, to: destination)
    if Task.isCancelled { return }
    refreshing = nil
    if let route {
      trip = PickupTrack.Trip(meters: route.distanceMeters, seconds: route.durationSeconds, from: from)
    }
  }
}
