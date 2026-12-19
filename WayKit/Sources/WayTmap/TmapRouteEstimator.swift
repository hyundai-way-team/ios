import Foundation
import WayData
import WayDomain

@MainActor
public final class TmapRouteEstimator: RouteEstimator {
  public nonisolated static let askEveryMillis: Int64 = 120_000
  public nonisolated static let timeoutMillis: Int64 = TmapClient.callTimeoutMillis
  public nonisolated static let previewReserve = 10

  private let client: TmapClient
  private let fallback: any RouteEstimator
  private let clock: any WayClock
  private let timeoutMillis: Int64
  private var lastFromTmap = false

  public init(
    client: TmapClient,
    fallback: any RouteEstimator,
    clock: any WayClock = SystemClock(),
    timeoutMillis: Int64 = TmapRouteEstimator.timeoutMillis
  ) {
    self.client = client
    self.fallback = fallback
    self.clock = clock
    self.timeoutMillis = timeoutMillis
  }

  public static func wrap(_ fallback: any RouteEstimator, client: TmapClient?, clock: any WayClock = SystemClock()) -> any RouteEstimator {
    guard let client else { return fallback }
    return TmapRouteEstimator(client: client, fallback: fallback, clock: clock)
  }

  public var refreshMillis: Int64 { lastFromTmap ? Self.askEveryMillis : fallback.refreshMillis }

  public func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    let route = await askWithinTimeout(from: from, to: to, reserve: 0)
    lastFromTmap = route != nil
    if let route { return Self.preview(route, from: from, to: to) }
    return try await fallback.estimate(from: from, to: to)
  }

  public func preview(from: LatLng, to: LatLng) async throws -> RoutePreview {
    if let route = await askWithinTimeout(from: from, to: to, reserve: Self.previewReserve) {
      return Self.preview(route, from: from, to: to)
    }
    return try await fallback.preview(from: from, to: to)
  }

  public nonisolated static func preview(_ route: TmapRoute, from: LatLng, to: LatLng) -> RoutePreview {
    RoutePreview(distanceMeters: route.meters, durationSeconds: route.seconds, path: route.path.count >= 2 ? route.path : [from, to])
  }

  private func askWithinTimeout(from: LatLng, to: LatLng, reserve: Int) async -> TmapRoute? {
    let client = self.client
    let clock = self.clock
    let timeoutMillis = self.timeoutMillis
    return await withTaskGroup(of: TmapRoute?.self) { group in
      group.addTask {
        if case .found(let route) = await client.carRoute(from: from, to: to, detail: .full, reserve: reserve), route.meters >= 0, route.seconds >= 0 {
          return route
        }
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
