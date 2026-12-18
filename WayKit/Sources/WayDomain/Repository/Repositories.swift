@MainActor
public protocol PickupRepository: AnyObject, Sendable {
  func create(plan: PickupPlan, arrivalAtMillis: Int64) async -> ApiState<CreatedPickup>

  func passengerStatus(pickupId: String) -> Feed<PassengerStatus>

  func reportDriver(pickupId: String, location: LatLng?, remainingSeconds: Int, remainingMeters: Int, arrivalAtMillis: Int64) async -> ApiState<Void>

  func notifyEtaChanged(pickupId: String, previousArrivalAtMillis: Int64, arrivalAtMillis: Int64) async -> ApiState<Void>

  func notifyArrivingSoon(pickupId: String, arrivalAtMillis: Int64) async -> ApiState<Void>

  func reportArrived(pickupId: String, arrivedAtMillis: Int64, waitSeconds: Int) async -> ApiState<Void>

  func complete(pickupId: String, outcome: PickupOutcome) async -> ApiState<Void>
}

@MainActor
public protocol PickupHistoryRepository: AnyObject, Sendable {
  func recent(limit: Int) async -> [PickupRecord]

  func save(_ record: PickupRecord) async throws
}

@MainActor
public protocol PlaceRepository: AnyObject, Sendable {
  func search(_ query: String) async -> [Place]

  func describe(_ location: LatLng) async -> LocationDescription
}

@MainActor
public protocol StopRestrictionRepository: AnyObject, Sendable {
  func zonesNear(_ location: LatLng, radiusMeters: Int) async -> ApiState<[RestrictedZone]>
}

@MainActor
public protocol VehicleProfileRepository: AnyObject, Sendable {
  func myVehicle() async -> MyVehicle
}
