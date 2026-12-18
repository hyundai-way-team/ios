import WayDomain

@MainActor
public final class ServerRouteEstimator: RouteEstimator {
  public nonisolated static let askEveryMillis: Int64 = 60_000

  private let api: any CarRouteAPI
  private let fallback: any RouteEstimator

  public init(api: any CarRouteAPI, fallback: any RouteEstimator = StraightLineRouteEstimator()) {
    self.api = api
    self.fallback = fallback
  }

  public var refreshMillis: Int64 { Self.askEveryMillis }

  public func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    if case .success(let route) = await api.carRoute(from: from, to: to), route.meters >= 0, route.seconds >= 0 {
      return RoutePreview(distanceMeters: route.meters, durationSeconds: route.seconds, path: [from, to])
    }
    return try await fallback.estimate(from: from, to: to)
  }
}
