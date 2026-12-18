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
    case .noLocation: "현재 위치를 알 수 없어요. 위치 권한을 확인해 주세요."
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
    try handoff.navigate(to: destination, name: name)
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
    location.stopTracking()
  }

  private func track(_ destination: LatLng) async {
    var trip: PickupTrack.Trip?
    var tripAt: Int64 = 0
    while !Task.isCancelled {
      let here = await location.currentLocation()
      if Task.isCancelled { return }
      if let here, trip == nil || clock.now() - tripAt >= PickupTrack.tripRefreshMillis {
        if let route = try? await estimator.estimate(from: here, to: destination) {
          trip = PickupTrack.Trip(meters: route.distanceMeters, seconds: route.durationSeconds, from: here)
          tripAt = clock.now()
        }
        if Task.isCancelled { return }
      }
      if let progress = PickupTrack.progress(here, destination: destination, trip: trip, now: clock.now()) {
        events.send(progress)
      }
      if PickupTrack.arrived(here, destination: destination) {
        events.send(.arrived(atMillis: clock.now()))
        tracking = nil
        return
      }
      do {
        try await clock.sleep(milliseconds: PickupTrack.pollMillis)
      } catch {
        return
      }
    }
  }
}
