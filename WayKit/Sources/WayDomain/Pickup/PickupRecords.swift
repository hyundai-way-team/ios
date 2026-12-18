import Foundation

public enum PickupRecords {
  public static let max = 20

  public static func of(_ state: PickupState, _ outcome: PickupOutcome, endedAtMillis: Int64) -> PickupRecord {
    PickupRecord(
      id: state.id,
      passenger: state.plan.passenger,
      place: state.plan.place,
      pickupPoint: state.plan.pickupPoint,
      boarded: outcome.boarded,
      pickupLocationChanges: outcome.pickupLocationChanges,
      waitedSeconds: outcome.waitedSeconds,
      endedAtMillis: endedAtMillis
    )
  }

  public static func add(_ history: [PickupRecord], _ record: PickupRecord, max: Int = max) -> [PickupRecord] {
    Array(([record] + history.filter { !isSame($0, record) }).prefix(max))
  }

  public static func isSame(_ a: PickupRecord, _ b: PickupRecord) -> Bool {
    isSame(a.passenger, a.pickupPoint, b.passenger, b.pickupPoint)
  }

  public static func isSame(_ passengerA: Contact, _ pointA: PickupPoint, _ passengerB: Contact, _ pointB: PickupPoint) -> Bool {
    PhoneNumbers.digits(passengerA.phone) == PhoneNumbers.digits(passengerB.phone) && pointA.description.title == pointB.description.title
  }
}

public enum StopRestrictionRules {
  public static func check(_ location: LatLng, arrivalAtMillis: Int64, zones: [RestrictedZone], timeZone: TimeZone = .seoul) -> StopRestriction {
    let at = ZonedTime(epochMillis: arrivalAtMillis, timeZone: timeZone)
    let hit = zones.first { zone in
      !zone.path.isEmpty && Geo.distanceToPathMeters(location, zone.path) <= zone.radiusMeters && (zone.schedule?.isActive(at: at) ?? true)
    }
    return hit.map { .noStopping($0) } ?? .notFound
  }
}
