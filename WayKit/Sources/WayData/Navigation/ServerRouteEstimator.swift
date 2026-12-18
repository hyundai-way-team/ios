import WayDomain

@MainActor
public final class ServerRouteEstimator: RouteEstimator {
  public nonisolated static let askEveryMillis: Int64 = 60_000
  public nonisolated static let timeoutMillis: Int64 = 8_000

  private let api: any CarRouteAPI
  private let fallback: any RouteEstimator
  private let clock: any WayClock
  private let timeoutMillis: Int64

  public init(
    api: any CarRouteAPI,
    fallback: any RouteEstimator = StraightLineRouteEstimator(),
    clock: any WayClock = SystemClock(),
    timeoutMillis: Int64 = ServerRouteEstimator.timeoutMillis
  ) {
    self.api = api
    self.fallback = fallback
    self.clock = clock
    self.timeoutMillis = timeoutMillis
  }

  public var refreshMillis: Int64 { Self.askEveryMillis }

  public func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    if let route = await askWithinTimeout(from: from, to: to), route.meters >= 0, route.seconds >= 0 {
      return RoutePreview(distanceMeters: route.meters, durationSeconds: route.seconds, path: [from, to])
    }
    return try await fallback.estimate(from: from, to: to)
  }

  private func askWithinTimeout(from: LatLng, to: LatLng) async -> CarRouteResponse? {
    let api = self.api
    let clock = self.clock
    let timeoutMillis = self.timeoutMillis
    return await withTaskGroup(of: CarRouteResponse?.self) { group in
      group.addTask {
        if case .success(let route) = await api.carRoute(from: from, to: to) { return route }
        return nil
      }
      group.addTask {
        try? await clock.sleep(milliseconds: timeoutMillis)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }
}
