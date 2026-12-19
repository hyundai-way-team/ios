import WayDomain

public enum TmapRetention {
  public static let keepMillis: Int64 = 24 * 60 * 60 * 1_000
  public static let placeIdPrefix = "tmap:"

  public static func isTmap(_ place: Place) -> Bool {
    place.id.hasPrefix(placeIdPrefix)
  }

  public static func expired(savedAtMillis: Int64?, now: Int64) -> Bool {
    guard let savedAtMillis else { return true }
    return now - savedAtMillis >= keepMillis
  }

  public static func withoutExpiredTmap(_ record: PickupRecord, now: Int64) -> PickupRecord {
    guard let place = record.place, isTmap(place), expired(savedAtMillis: record.endedAtMillis, now: now) else { return record }
    var kept = record
    kept.place = nil
    kept.pickupPoint.distanceFromPlaceMeters = nil
    return kept
  }
}
