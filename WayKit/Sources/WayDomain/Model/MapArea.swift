public struct MapArea: Hashable, Sendable {
  public let center: LatLng
  public let radiusMeters: Int

  public init(center: LatLng, radiusMeters: Int) {
    self.center = center
    self.radiusMeters = radiusMeters
  }

  public func covers(_ center: LatLng, visibleRadiusMeters: Int) -> Bool {
    Geo.distanceMeters(self.center, center) + Double(visibleRadiusMeters) <= Double(radiusMeters)
  }

  static let margin = 1.5
  static let minMeters = 300
  static let maxMeters = 5_000

  public static func around(_ center: LatLng, visibleRadiusMeters: Int) -> MapArea {
    MapArea(center: center, radiusMeters: min(max((Double(visibleRadiusMeters) * margin).roundedInt(), minMeters), maxMeters))
  }
}

public enum PickupZones {
  public static let radiusMeters = 300

  public static func around(_ pickup: LatLng, _ zones: [RestrictedZone], radiusMeters: Int = radiusMeters) -> [RestrictedZone] {
    zones.filter { Geo.distanceToPathMeters(pickup, $0.path) - $0.radiusMeters <= Double(radiusMeters) }
  }

  public static func areaFor(_ pickup: LatLng) -> MapArea { MapArea.around(pickup, visibleRadiusMeters: radiusMeters) }

  public static func needsReload(_ loaded: MapArea?, _ pickup: LatLng) -> Bool {
    loaded?.covers(pickup, visibleRadiusMeters: radiusMeters) != true
  }
}
