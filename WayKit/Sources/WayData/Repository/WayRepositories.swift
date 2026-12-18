import WayDomain

@MainActor
public final class WayPickupRepository: PickupRepository {
  private let api: any WayAPI
  private let updates: any PassengerUpdates

  public init(api: any WayAPI, updates: any PassengerUpdates) {
    self.api = api
    self.updates = updates
  }

  public func create(plan: PickupPlan, arrivalAtMillis: Int64) async -> ApiState<CreatedPickup> {
    await api.createPickup(plan.createPickupRequest(arrivalAtMillis: arrivalAtMillis)).map { CreatedPickup(id: $0.pickupId, shareUrl: $0.shareUrl) }
  }

  public func passengerStatus(pickupId: String) -> Feed<PassengerStatus> {
    updates.passengerUpdates(pickupId: pickupId).map(\.domain).removeDuplicates()
  }

  public func reportDriver(pickupId: String, location: LatLng?, remainingSeconds: Int, remainingMeters: Int, arrivalAtMillis: Int64) async -> ApiState<Void> {
    await api.reportDriver(
      pickupId: pickupId,
      DriverStatusRequest(location: location?.dto, remainingSeconds: remainingSeconds, remainingMeters: remainingMeters, arrivalAtEpochMillis: arrivalAtMillis)
    )
  }

  public func notifyEtaChanged(pickupId: String, previousArrivalAtMillis: Int64, arrivalAtMillis: Int64) async -> ApiState<Void> {
    await api.sendNotification(
      pickupId: pickupId,
      NotificationRequest(type: NotificationType.etaChanged, arrivalAtEpochMillis: arrivalAtMillis, previousArrivalAtEpochMillis: previousArrivalAtMillis)
    )
  }

  public func notifyArrivingSoon(pickupId: String, arrivalAtMillis: Int64) async -> ApiState<Void> {
    await api.sendNotification(pickupId: pickupId, NotificationRequest(type: NotificationType.arrivingSoon, arrivalAtEpochMillis: arrivalAtMillis))
  }

  public func reportArrived(pickupId: String, arrivedAtMillis: Int64, waitSeconds: Int) async -> ApiState<Void> {
    await api.reportArrival(pickupId: pickupId, ArrivalRequest(arrivedAtEpochMillis: arrivedAtMillis, waitSeconds: waitSeconds))
  }

  public func complete(pickupId: String, outcome: PickupOutcome) async -> ApiState<Void> {
    await api.completePickup(pickupId: pickupId, outcome.request)
  }
}

@MainActor
public final class WayStopRestrictionRepository: StopRestrictionRepository {
  private let api: any WayAPI

  public init(api: any WayAPI) {
    self.api = api
  }

  public func zonesNear(_ location: LatLng, radiusMeters: Int) async -> ApiState<[RestrictedZone]> {
    await api.stopZones(lat: location.latitude, lng: location.longitude, radiusMeters: radiusMeters).map { $0.map(\.domain) }
  }
}

@MainActor
public final class FixedVehicleProfile: VehicleProfileRepository {
  public nonisolated static let demo = MyVehicle(description: "흰색 아반떼", plateNumber: "12가 3456", driverName: "김도윤")

  private let load: @MainActor () -> MyVehicle?

  public init(load: @escaping @MainActor () -> MyVehicle? = { nil }) {
    self.load = load
  }

  public func myVehicle() async -> MyVehicle { load() ?? Self.demo }
}
