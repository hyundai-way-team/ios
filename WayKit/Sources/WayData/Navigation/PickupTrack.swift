import WayDomain

public enum PickupTrack {
  public static let pollMillis: Int64 = 3_000
  public static let tripRefreshMillis: Int64 = 15_000
  public static let arriveMeters = 35.0

  public struct Trip: Hashable, Sendable {
    public let meters: Int
    public let seconds: Int
    public let from: LatLng?

    public init(meters: Int, seconds: Int, from: LatLng?) {
      self.meters = meters
      self.seconds = seconds
      self.from = from
    }
  }

  public static func progress(_ here: LatLng?, destination: LatLng, trip: Trip?, now: Int64) -> NavEvent? {
    if here == nil && trip == nil { return nil }
    let meters: Int
    let seconds: Int
    if let trip {
      var ratio = 1.0
      if let here, let from = trip.from {
        let then = max(Geo.distanceMeters(from, destination), 1.0)
        ratio = min(max(Geo.distanceMeters(here, destination) / then, 0.0), 1.5)
      }
      meters = (Double(trip.meters) * ratio).roundedInt()
      seconds = (Double(trip.seconds) * ratio).roundedInt()
    } else {
      let m = Geo.distanceMeters(here!, destination) * StraightLineRouteEstimator.detour
      meters = m.roundedInt()
      seconds = (m / StraightLineRouteEstimator.metersPerSecond).roundedInt()
    }
    return .progress(location: here, remainingSeconds: seconds, remainingMeters: meters, arrivalAtMillis: now + Int64(seconds) * 1000)
  }

  public static func arrived(_ here: LatLng?, destination: LatLng) -> Bool {
    guard let here else { return false }
    return Geo.distanceMeters(here, destination) <= arriveMeters
  }
}

@MainActor
public protocol RouteEstimator: AnyObject, Sendable {
  func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview

  func preview(from: LatLng, to: LatLng) async throws -> RoutePreview

  var refreshMillis: Int64 { get }
}

extension RouteEstimator {
  public var refreshMillis: Int64 { PickupTrack.tripRefreshMillis }

  public func preview(from: LatLng, to: LatLng) async throws -> RoutePreview {
    try await estimate(from: from, to: to)
  }
}

@MainActor
public final class StraightLineRouteEstimator: RouteEstimator {
  public nonisolated static let detour = 1.3
  public nonisolated static let metersPerSecond = 7.0

  public init() {}

  public func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    let meters = Geo.distanceMeters(from, to) * Self.detour
    return RoutePreview(distanceMeters: meters.roundedInt(), durationSeconds: (meters / Self.metersPerSecond).roundedInt(), path: [from, to])
  }
}
