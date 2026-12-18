import WayDomain

public struct PickupCandidate: Hashable, Codable, Sendable {
  public var passenger: Contact
  public var place: Place?
  public var pickupPoint: LatLng
  public var destination: Place?

  public init(passenger: Contact, place: Place?, pickupPoint: LatLng, destination: Place? = nil) {
    self.passenger = passenger
    self.place = place
    self.pickupPoint = pickupPoint
    self.destination = destination
  }

  public init(record: PickupRecord) {
    self.init(passenger: record.passenger, place: record.place, pickupPoint: record.pickupPoint.location)
  }

  public func plan(check: PickupPointCheck, vehicle: MyVehicle) -> PickupPlan {
    PickupPlan(
      passenger: passenger,
      place: place,
      pickupPoint: check.point,
      restriction: check.restriction,
      route: check.route,
      vehicle: vehicle,
      destination: destination
    )
  }
}
