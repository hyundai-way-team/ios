@MainActor
public struct CheckPickupPointUseCase {
  static let zoneSearchMeters = 100

  private let places: any PlaceRepository
  private let restrictions: any StopRestrictionRepository
  private let navigator: any Navigator
  private let clock: any WayClock

  public init(places: any PlaceRepository, restrictions: any StopRestrictionRepository, navigator: any Navigator, clock: any WayClock) {
    self.places = places
    self.restrictions = restrictions
    self.navigator = navigator
    self.clock = clock
  }

  public func callAsFunction(_ location: LatLng, place: Place?) async throws -> PickupPointCheck {
    async let description = places.describe(location)
    let route = try await navigator.preview(destination: location, name: place?.name ?? "픽업 위치")
    let arrival = clock.now() + Int64(route.durationSeconds) * 1000
    let zones = try await restrictions.zonesNear(location, radiusMeters: Self.zoneSearchMeters).get()
    let restriction = StopRestrictionRules.check(location, arrivalAtMillis: arrival, zones: zones)
    let distance = place.map { Geo.distanceMeters($0.location, location).roundedInt() }
    return PickupPointCheck(
      point: PickupPoint(location: location, description: await description, distanceFromPlaceMeters: distance),
      route: route,
      arrivalAtMillis: arrival,
      restriction: restriction
    )
  }
}
