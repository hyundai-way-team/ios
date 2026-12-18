import WayDomain

extension LatLngDto {
  public var domain: LatLng { LatLng(lat, lng) }
}

extension LatLng {
  public var dto: LatLngDto { LatLngDto(lat: latitude, lng: longitude) }
}

extension PassengerStatusResponse {
  public var domain: PassengerStatus {
    PassengerStatus(
      linkOpened: linkOpened,
      sharing: LocationSharing(rawValue: sharing) ?? .notYet,
      location: location?.domain,
      late: late,
      walk: walk.map { WalkRoute(path: $0.path.map(\.domain), meters: $0.meters, seconds: $0.seconds) }
    )
  }
}

extension PickupPlan {
  public func createPickupRequest(arrivalAtMillis: Int64) -> CreatePickupRequest {
    CreatePickupRequest(
      passengerName: passenger.name,
      passengerCallName: passenger.callName,
      placeName: place?.name,
      pickupPoint: pickupPoint.location.dto,
      pickupTitle: pickupPoint.description.title,
      pickupDetail: pickupPoint.description.detail,
      arrivalAtEpochMillis: arrivalAtMillis,
      vehicleDescription: vehicle.description,
      plateNumber: vehicle.plateNumber,
      driverName: vehicle.driverName,
      driverCallName: CallNames.of(vehicle.driverName)
    )
  }
}

extension PickupOutcome {
  public var request: CompletePickupRequest {
    CompletePickupRequest(
      boarded: boarded,
      boardedAtEpochMillis: boardedAtMillis,
      waitedSeconds: waitedSeconds,
      pickupLocationChanges: pickupLocationChanges,
      boardingSource: boardingSource?.rawValue
    )
  }
}

extension PlaceResponse {
  public var domain: Place { Place(id: id, name: name, address: address, location: location.domain) }
}

extension LocationDescriptionResponse {
  public var domain: LocationDescription { LocationDescription(title: title, detail: detail) }
}

extension StopZoneResponse {
  public var domain: RestrictedZone {
    var schedule: ZoneSchedule?
    if let days, let startMinute, let endMinute {
      schedule = ZoneSchedule(days: Set(days.compactMap(DayOfWeek.init(serverName:))), startMinute: startMinute, endMinute: endMinute)
    }
    return RestrictedZone(id: id, name: name, rule: rule, path: path.map(\.domain), radiusMeters: radiusMeters, schedule: schedule)
  }
}
